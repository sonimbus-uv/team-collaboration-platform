defmodule SonimbusFiles.CoreChannelAccess do
  @behaviour SonimbusFiles.ChannelPermissions
  @timeout_ms 1_500

  @impl true
  def check(%{user_id: user_id, channel_id: channel_id, action: action}) do
    config = Application.fetch_env!(:sonimbus_files, __MODULE__)

    with %URI{scheme: "https", host: host, userinfo: nil, query: nil, fragment: nil} = origin
         when is_binary(host) <- URI.parse(config[:url] || ""),
         true <- origin.path in [nil, "", "/"],
         {:ok, token} <- read_token(config[:token_file]),
         ca_file when is_binary(ca_file) <- config[:ca_file],
         {:ok, %Req.Response{status: 200, body: %{"data" => %{"allowed" => allowed}}}}
         when is_boolean(allowed) <-
           Req.get(%{origin | path: "/internal/v1/channels/#{channel_id}/access"},
             params: [user_id: user_id, action: access_action(action)],
             auth: {:bearer, token},
             connect_options: [timeout: @timeout_ms, transport_opts: [cacertfile: ca_file]],
             receive_timeout: @timeout_ms,
             compressed: false,
             redirect: false,
             retry: false
           ) do
      {:ok, allowed}
    else
      _ -> {:error, :unavailable}
    end
  end

  defp access_action(:upload_file), do: "write"
  defp access_action(:download_file), do: "read"

  defp read_token(path) when is_binary(path) do
    with {:ok, contents} <- File.read(path),
         "svc_" <> encoded = token <- String.trim(contents),
         {:ok, <<_::256>>} <- Base.url_decode64(encoded, padding: false) do
      {:ok, token}
    end
  end

  defp read_token(_path), do: :error
end
