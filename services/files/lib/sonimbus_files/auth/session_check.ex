defmodule SonimbusFiles.Auth.SessionCheck do
  @moduledoc false

  alias SonimbusFiles.Failure
  alias SonimbusFiles.Integrations.{DependencyHttp, ServiceCredential}

  def confirm(%{user_id: user_id, session_id: session_id} = identity) do
    config = Application.fetch_env!(:sonimbus_files, __MODULE__)
    payload = %{account_id: user_id, sid: session_id}

    with {:ok, url} <- authority_url(config[:url]),
         {:ok, service_token} <- ServiceCredential.read(config[:service_token_file], :auth),
         {:ok, body} <- request(url, service_token, payload, config[:ca_file]) do
      session_result(body, identity)
    end
  end

  defp authority_url(url) do
    case URI.parse(url || "") do
      %URI{scheme: "https", host: host, userinfo: nil} = authority when is_binary(host) ->
        {:ok, authority}

      _invalid ->
        Failure.error(:auth, :check_session, :invalid_configuration)
    end
  end

  defp request(url, service_token, payload, ca_file) do
    options = [auth: {:bearer, service_token}, json: payload] ++ DependencyHttp.options(ca_file)

    url
    |> Req.post(options)
    |> DependencyHttp.json_body(:auth, :check_session)
  end

  defp session_result(
         %{
           "account_id" => user_id,
           "sid" => session_id,
           "active" => false,
           "session_expires_at" => nil
         },
         %{user_id: user_id, session_id: session_id}
       ),
       do: {:error, :unauthorized}

  defp session_result(
         %{
           "account_id" => user_id,
           "sid" => session_id,
           "active" => true,
           "session_expires_at" => expiration
         },
         %{user_id: user_id, session_id: session_id}
       )
       when is_binary(expiration) do
    case DateTime.from_iso8601(expiration) do
      {:ok, deadline, 0} ->
        if DateTime.after?(deadline, DateTime.utc_now()), do: :ok, else: {:error, :unauthorized}

      _invalid ->
        Failure.error(:auth, :check_session, :invalid_expiration)
    end
  end

  defp session_result(_body, _identity),
    do: Failure.error(:auth, :check_session, :invalid_response)
end
