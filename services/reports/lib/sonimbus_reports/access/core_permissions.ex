defmodule SonimbusReports.Access.CorePermissions do
  @moduledoc "Checks group report permissions through the private HTTPS gateway."

  @behaviour SonimbusReports.Access.Permissions

  alias Sonimbus.{AccessTokens, HTTP}
  alias SonimbusReports.Access.ServiceCredential

  @path "/internal/v1/groups/check-access"

  @impl true
  def check(account_id, group_id) do
    config = Application.fetch_env!(:sonimbus_reports, __MODULE__)
    params = %{user_id: account_id, group_id: group_id, action: "view_reports"}

    with {:ok, headers} <- ServiceCredential.headers(config[:credential_path]),
         {:ok, 200, body} <-
           HTTP.request(:post, config[:url] <> @path, headers,
             json: params,
             cacertfile: config[:cacertfile]
           ),
         {:ok, result} <- AccessTokens.decode_json_object(body) do
      decision(result)
    else
      _ -> {:error, :unavailable}
    end
  end

  defp decision(%{"allowed" => true}), do: :ok
  defp decision(%{"allowed" => false}), do: {:error, :forbidden}
  defp decision(_result), do: {:error, :unavailable}
end
