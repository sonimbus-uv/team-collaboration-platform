defmodule SonimbusFiles.DependencyAdaptersTest do
  use ExUnit.Case, async: false

  alias SonimbusFiles.Auth.{AccessToken, PublicKeys, SessionCheck}
  alias SonimbusFiles.Failure
  alias SonimbusFiles.Integrations.{CoreChannelAccess, ServiceCredential}

  @issuer "https://issuer.example.test"
  @key_id "files-test-key"

  defmodule TestEndpoint do
    @moduledoc false

    import Plug.Conn

    def init(options), do: options

    def call(conn, {owner, response}) do
      {:ok, body, conn} = read_body(conn)

      send(
        owner,
        {:dependency_request, conn.method, conn.request_path, conn.query_string, conn.req_headers,
         body}
      )

      {status, payload, delay_ms} = Agent.get(response, &Function.identity/1)
      Process.sleep(delay_ms)

      conn
      |> put_resp_content_type("application/json")
      |> send_resp(status, Jason.encode!(payload))
    end
  end

  setup_all do
    tls =
      :public_key.pkix_test_data(%{
        root: [digest: :sha256, key: {:rsa, 2048, 65_537}],
        peer: [
          digest: :sha256,
          key: {:rsa, 2048, 65_537},
          extensions: [{:Extension, {2, 5, 29, 17}, false, [{:dNSName, ~c"localhost"}]}]
        ]
      })

    %{tls: tls}
  end

  setup %{tls: tls} do
    directory = Path.join(System.tmp_dir!(), "sonimbus-files-test-#{Ecto.UUID.generate()}")
    File.mkdir!(directory)
    on_exit(fn -> File.rm_rf!(directory) end)

    ca_file = Path.join(directory, "test-ca.pem")
    root_certificates = Enum.map(tls[:cacerts], &{:Certificate, &1, :not_encrypted})
    File.write!(ca_file, :public_key.pem_encode(root_certificates))

    certfile = Path.join(directory, "test-server.pem")
    keyfile = Path.join(directory, "test-server.key")
    {key_type, encoded_key} = tls[:key]
    File.write!(certfile, :public_key.pem_encode([{:Certificate, tls[:cert], :not_encrypted}]))
    File.write!(keyfile, :public_key.pem_encode([{key_type, encoded_key, :not_encrypted}]))

    credential = "svc_" <> Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    credential_file = Path.join(directory, "service-credential")
    File.write!(credential_file, credential <> "\n")

    response = start_supervised!({Agent, fn -> {200, %{}, 0} end})

    server =
      start_supervised!(
        {Bandit,
         plug: {TestEndpoint, {self(), response}},
         scheme: :https,
         ip: {127, 0, 0, 1},
         port: 0,
         startup_log: false,
         certfile: certfile,
         keyfile: keyfile},
        id: :dependency_endpoint
      )

    {:ok, {_address, port}} = ThousandIsland.listener_info(server)
    origin = "https://localhost:#{port}"
    jwks_url = origin <> "/jwks"

    override_config(AccessToken, issuer: @issuer, jwks_url: jwks_url, jwks_ca_file: ca_file)

    override_config(SessionCheck,
      url: origin <> "/internal/v1/sessions/check",
      ca_file: ca_file,
      service_token_file: credential_file
    )

    override_config(CoreChannelAccess, url: origin, ca_file: ca_file, token_file: credential_file)

    %{
      response: response,
      jwks_url: jwks_url,
      credential: credential,
      credential_file: credential_file,
      identity: %{user_id: Ecto.UUID.generate(), session_id: Ecto.UUID.generate()}
    }
  end

  test "verifies a signed access token against the configured key set", context do
    {public_key, private_key} = :crypto.generate_key(:eddsa, :ed25519)
    respond(context, 200, %{keys: [jwk(public_key)]})

    token = signed_token(private_key, claims(context.identity))
    assert AccessToken.verify(token) == {:ok, context.identity}
    assert_received {:dependency_request, "GET", "/jwks", "", _headers, ""}
  end

  test "rejects tokens with invalid claims or unsupported headers before fetching keys",
       context do
    {_public_key, private_key} = :crypto.generate_key(:eddsa, :ed25519)
    valid_claims = claims(context.identity)

    for invalid_claims <- [
          %{valid_claims | iat: valid_claims.iat - 300, exp: valid_claims.iat - 60},
          %{valid_claims | iss: "https://other.example.test"},
          %{valid_claims | aud: "sonimbus-files"},
          %{valid_claims | exp: "tomorrow"},
          %{valid_claims | sub: 42}
        ] do
      assert AccessToken.verify(signed_token(private_key, invalid_claims)) ==
               {:error, :unauthorized}
    end

    assert AccessToken.verify(signed_token(private_key, valid_claims, %{crit: ["custom"]})) ==
             {:error, :unauthorized}

    assert AccessToken.verify("invalid-token") == {:error, :unauthorized}
    assert AccessToken.verify(String.duplicate("a", 8_193)) == {:error, :unauthorized}
    refute_received {:dependency_request, _, _, _, _, _}
  end

  test "rejects an incorrect signature and propagates failures from the key authority", context do
    {public_key, _private_key} = :crypto.generate_key(:eddsa, :ed25519)
    {_other_public_key, other_private_key} = :crypto.generate_key(:eddsa, :ed25519)
    token = signed_token(other_private_key, claims(context.identity))

    respond(context, 200, %{keys: [jwk(public_key)]})
    assert AccessToken.verify(token) == {:error, :unauthorized}

    respond(context, 503, %{error: "unavailable"})

    assert {:error, %Failure{dependency: :auth, operation: :fetch_jwks, status: 503}} =
             AccessToken.verify(token)
  end

  test "rejects missing, ambiguous and malformed public keys", context do
    {public_key, _private_key} = :crypto.generate_key(:eddsa, :ed25519)
    valid_key = jwk(public_key)

    respond(context, 200, %{keys: [valid_key]})
    assert PublicKeys.fetch(context.jwks_url, "unknown") == {:error, :unauthorized}

    respond(context, 200, %{keys: [valid_key, valid_key]})

    assert {:error, %Failure{reason: :duplicate_key_id}} =
             PublicKeys.fetch(context.jwks_url, @key_id)

    for invalid_key <- [
          Map.put(valid_key, :d, "private"),
          %{valid_key | x: "short"},
          %{kid: @key_id}
        ] do
      respond(context, 200, %{keys: [invalid_key]})

      assert {:error, %Failure{reason: :invalid_public_key}} =
               PublicKeys.fetch(context.jwks_url, @key_id)
    end

    respond(context, 200, %{keys: []})

    assert {:error, %Failure{reason: :invalid_response}} =
             PublicKeys.fetch(context.jwks_url, @key_id)

    for invalid_url <- [nil, "http://issuer.example.test/jwks"] do
      assert {:error, %Failure{reason: :invalid_configuration}} =
               PublicKeys.fetch(invalid_url, @key_id)
    end
  end

  test "sends the session identity, service credential and request ID to Auth", context do
    identity = context.identity
    request_id = "files-session-check-test"
    previous_metadata = Logger.metadata()
    Logger.metadata(request_id: request_id)

    try do
      respond(context, 200, session_body(identity, true, iso_time(300)))
      assert SessionCheck.confirm(identity) == :ok
    after
      Logger.reset_metadata(previous_metadata)
    end

    assert_received {:dependency_request, "POST", "/internal/v1/sessions/check", "", headers,
                     body}

    assert {"authorization", "Bearer " <> context.credential} in headers
    assert {"x-request-id", request_id} in headers

    assert Jason.decode!(body) == %{
             "account_id" => identity.user_id,
             "sid" => identity.session_id
           }
  end

  test "distinguishes inactive sessions from invalid responses and upstream failures", context do
    identity = context.identity

    for body <- [session_body(identity, false, nil), session_body(identity, true, iso_time(-300))] do
      respond(context, 200, body)
      assert SessionCheck.confirm(identity) == {:error, :unauthorized}
    end

    respond(context, 200, session_body(identity, true, "tomorrow"))
    assert {:error, %Failure{reason: :invalid_expiration}} = SessionCheck.confirm(identity)

    mismatched_identity = %{identity | session_id: Ecto.UUID.generate()}
    respond(context, 200, session_body(mismatched_identity, true, iso_time(300)))
    assert {:error, %Failure{reason: :invalid_response}} = SessionCheck.confirm(identity)

    respond(context, 502, %{error: "unavailable"})

    assert {:error, %Failure{operation: :check_session, reason: :unexpected_status, status: 502}} =
             SessionCheck.confirm(identity)
  end

  test "sends the correct read and write queries to Core and preserves denials", context do
    user_id = context.identity.user_id
    channel_id = Ecto.UUID.generate()
    path = "/internal/v1/channels/#{channel_id}/access"

    for {action, permission, allowed} <- [
          {:upload_file, "write", true},
          {:download_file, "read", false}
        ] do
      respond(context, 200, %{data: %{allowed: allowed}})

      assert CoreChannelAccess.check(%{user_id: user_id, channel_id: channel_id, action: action}) ==
               {:ok, allowed}

      assert_received {:dependency_request, "GET", ^path, query, headers, ""}
      assert URI.decode_query(query) == %{"user_id" => user_id, "action" => permission}
      assert {"authorization", "Bearer " <> context.credential} in headers
    end
  end

  test "preserves invalid Core responses and upstream errors", context do
    request = %{
      user_id: context.identity.user_id,
      channel_id: Ecto.UUID.generate(),
      action: :download_file
    }

    respond(context, 200, %{data: %{allowed: "true"}})
    assert {:error, %Failure{reason: :invalid_response}} = CoreChannelAccess.check(request)

    respond(context, 503, %{error: "unavailable"})

    assert {:error, %Failure{reason: :unexpected_status, status: 503}} =
             CoreChannelAccess.check(request)
  end

  test "reports an unavailable authority without granting access", context do
    stop_supervised!(:dependency_endpoint)

    assert {:error, %Failure{dependency: :auth, operation: :check_session, reason: :econnrefused}} =
             SessionCheck.confirm(context.identity)

    request = %{
      user_id: context.identity.user_id,
      channel_id: Ecto.UUID.generate(),
      action: :download_file
    }

    assert {:error,
            %Failure{dependency: :core, operation: :check_channel_access, reason: :econnrefused}} =
             CoreChannelAccess.check(request)
  end

  test "reports a session authority timeout without granting access", context do
    respond(context, 200, session_body(context.identity, true, iso_time(300)), 2_000)

    assert {:error, %Failure{dependency: :auth, operation: :check_session, reason: :timeout}} =
             SessionCheck.confirm(context.identity)
  end

  test "rejects missing and malformed service credentials", context do
    assert {:error, %Failure{reason: :missing_configuration}} = ServiceCredential.read(nil, :auth)

    assert {:error, %Failure{reason: :enoent}} =
             ServiceCredential.read(context.credential_file <> "-missing", :core)

    for invalid_credential <- ["invalid", "svc_short"] do
      File.write!(context.credential_file, invalid_credential)

      assert {:error, %Failure{operation: :read_service_credential, reason: :invalid_credential}} =
               SessionCheck.confirm(context.identity)
    end
  end

  defp sign_segment(term), do: term |> Jason.encode!() |> Base.url_encode64(padding: false)

  defp signed_token(private_key, claims, overrides \\ %{}) do
    header = Map.merge(%{alg: "EdDSA", typ: "at+jwt", kid: @key_id}, overrides)
    signing_input = sign_segment(header) <> "." <> sign_segment(claims)
    signature = :crypto.sign(:eddsa, :none, signing_input, [private_key, :ed25519])
    signing_input <> "." <> Base.url_encode64(signature, padding: false)
  end

  defp jwk(key),
    do: %{kid: @key_id, kty: "OKP", crv: "Ed25519", x: Base.url_encode64(key, padding: false)}

  defp claims(identity) do
    issued_at = System.system_time(:second)

    %{
      iss: @issuer,
      aud: ["sonimbus-files"],
      sub: identity.user_id,
      sid: identity.session_id,
      jti: Ecto.UUID.generate(),
      iat: issued_at,
      exp: issued_at + 300
    }
  end

  defp session_body(identity, active, expiration) do
    %{
      account_id: identity.user_id,
      sid: identity.session_id,
      active: active,
      session_expires_at: expiration
    }
  end

  defp iso_time(offset),
    do: DateTime.utc_now() |> DateTime.add(offset, :second) |> DateTime.to_iso8601()

  defp respond(%{response: response}, status, payload, delay_ms \\ 0) do
    Agent.update(response, fn _previous -> {status, payload, delay_ms} end)
  end

  defp override_config(module, value) do
    app = :sonimbus_files
    previous = Application.fetch_env(app, module)
    Application.put_env(app, module, value)

    on_exit(fn ->
      case previous do
        {:ok, original} -> Application.put_env(app, module, original)
        :error -> Application.delete_env(app, module)
      end
    end)
  end
end
