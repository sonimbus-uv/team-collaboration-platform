defmodule SonimbusReports.Access.AuthSession do
  @moduledoc "Validates Reports access tokens and checks their sessions with Auth."

  @behaviour SonimbusReports.Access.Session

  alias Sonimbus.{AccessTokens, HTTP}
  alias SonimbusReports.Access.ServiceCredential

  @audience "sonimbus-reports"
  @session_path "/internal/v1/sessions/check"

  @impl true
  def check(token) do
    config = Application.fetch_env!(:sonimbus_reports, __MODULE__)

    with {:ok, claims} <- verify_token(token, config),
         {:ok, headers} <- ServiceCredential.headers(config[:credential_path]),
         {:ok, 200, body} <- query_session(claims, headers, config),
         {:ok, result} <- AccessTokens.decode_json_object(body) do
      check_result(result, claims)
    else
      {:error, :invalid} -> {:error, :invalid_session}
      _ -> {:error, :unavailable}
    end
  end

  defp verify_token(token, config) do
    AccessTokens.verify(token, issuer: config[:issuer], audience: @audience, jwks: __MODULE__)
  end

  defp query_session(claims, headers, config) do
    params = %{account_id: claims.user_id, sid: claims.session_id}

    HTTP.request(:post, config[:url] <> @session_path, headers,
      json: params,
      cacertfile: config[:cacertfile]
    )
  end

  defp check_result(
         %{
           "account_id" => account,
           "sid" => sid,
           "active" => true,
           "session_expires_at" => expiry
         },
         %{user_id: account, session_id: sid, expires_at: token_expiry}
       )
       when is_binary(expiry) do
    with {:ok, expires_at, 0} <- DateTime.from_iso8601(expiry),
         true <- token_expiry <= DateTime.to_unix(expires_at) do
      now = DateTime.utc_now()

      if DateTime.compare(expires_at, now) == :gt and token_expiry > DateTime.to_unix(now) do
        {:ok, %{active: true, account_id: account, sid: sid, session_expires_at: expiry}}
      else
        {:error, :invalid_session}
      end
    else
      _ -> {:error, :unavailable}
    end
  end

  defp check_result(
         %{"account_id" => account, "sid" => sid, "active" => false, "session_expires_at" => nil},
         %{user_id: account, session_id: sid}
       ),
       do: {:error, :invalid_session}

  defp check_result(_result, _claims), do: {:error, :unavailable}
end
