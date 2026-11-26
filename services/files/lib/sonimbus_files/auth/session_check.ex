defmodule SonimbusFiles.Auth.SessionCheck do
  @receive_timeout_ms 1_500

  def confirm(%{user_id: user_id, session_id: session_id} = identity) do
    config = Application.fetch_env!(:sonimbus_files, __MODULE__)
    payload = %{account_id: user_id, sid: session_id}

    with %URI{scheme: "https", host: host, userinfo: nil} = url when is_binary(host) <-
           URI.parse(config[:url] || ""),
         {:ok, service_token} <- read_service_token(config[:service_token_file]),
         {:ok, %Req.Response{status: 200, body: body}} <-
           Req.post(url,
             auth: {:bearer, service_token},
             json: payload,
             connect_options: connection_options(config[:ca_file]),
             receive_timeout: @receive_timeout_ms,
             compressed: false,
             redirect: false,
             retry: false
           ) do
      session_result(body, identity)
    else
      _failure -> {:error, :unavailable}
    end
  end

  defp read_service_token(nil), do: :error

  defp read_service_token(path) do
    with {:ok, contents} <- File.read(path),
         "svc_" <> encoded_token = token <- String.trim(contents),
         {:ok, <<_::256>>} <- Base.url_decode64(encoded_token, padding: false) do
      {:ok, token}
    end
  end

  defp connection_options(nil), do: [timeout: @receive_timeout_ms]

  defp connection_options(ca_file),
    do: [timeout: @receive_timeout_ms, transport_opts: [cacertfile: ca_file]]

  defp session_result(
         %{
           "account_id" => user_id,
           "sid" => session_id,
           "active" => active,
           "session_expires_at" => expiration
         },
         %{user_id: user_id, session_id: session_id}
       ) do
    case {active, expiration} do
      {false, nil} ->
        {:error, :unauthorized}

      {true, expiration} when is_binary(expiration) ->
        validate_expiration(expiration)

      _invalid ->
        {:error, :unavailable}
    end
  end

  defp session_result(_body, _identity), do: {:error, :unavailable}

  defp validate_expiration(expiration) do
    case DateTime.from_iso8601(expiration) do
      {:ok, deadline, 0} ->
        if DateTime.after?(deadline, DateTime.utc_now()), do: :ok, else: {:error, :unauthorized}

      _invalid ->
        {:error, :unavailable}
    end
  end
end
