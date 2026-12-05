defmodule SonimbusFiles.Integrations.CoreChannelAccess do
  @moduledoc false

  @behaviour SonimbusFiles.ChannelPermissions

  alias SonimbusFiles.Failure
  alias SonimbusFiles.Integrations.{DependencyHttp, ServiceCredential}

  @impl true
  def check(%{user_id: user_id, channel_id: channel_id, action: action}) do
    config = Application.fetch_env!(:sonimbus_files, __MODULE__)

    with {:ok, origin} <- access_origin(config[:url], config[:ca_file]),
         {:ok, credential} <- ServiceCredential.read(config[:token_file], :core),
         {:ok, body} <-
           request_decision(origin, channel_id, user_id, action, credential, config[:ca_file]) do
      access_decision(body)
    end
  end

  defp access_origin(url, ca_file) when is_binary(ca_file) do
    case URI.parse(url || "") do
      %URI{scheme: "https", host: host, path: path, userinfo: nil, query: nil, fragment: nil} =
          origin
      when is_binary(host) and path in [nil, "", "/"] ->
        {:ok, origin}

      _invalid ->
        invalid_configuration()
    end
  end

  defp access_origin(_url, _ca_file), do: invalid_configuration()

  defp invalid_configuration,
    do: Failure.error(:core, :check_channel_access, :invalid_configuration)

  defp request_decision(origin, channel_id, user_id, action, credential, ca_file) do
    options =
      [params: [user_id: user_id, action: access_action(action)], auth: {:bearer, credential}] ++
        DependencyHttp.options(ca_file)

    %{origin | path: "/internal/v1/channels/#{channel_id}/access"}
    |> Req.get(options)
    |> DependencyHttp.json_body(:core, :check_channel_access)
  end

  defp access_decision(%{"data" => %{"allowed" => allowed}}) when is_boolean(allowed),
    do: {:ok, allowed}

  defp access_decision(_body), do: Failure.error(:core, :check_channel_access, :invalid_response)

  defp access_action(:upload_file), do: "write"
  defp access_action(:download_file), do: "read"
end
