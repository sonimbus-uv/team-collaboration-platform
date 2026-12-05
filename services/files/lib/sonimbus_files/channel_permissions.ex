defmodule SonimbusFiles.ChannelPermissions do
  @moduledoc false

  alias SonimbusFiles.Failure

  @type action :: :upload_file | :download_file
  @callback check(map()) :: {:ok, boolean()} | {:error, Failure.t() | :unavailable}

  @spec authorize(Ecto.UUID.t(), Ecto.UUID.t(), action()) ::
          :ok | {:error, :forbidden | Failure.t()}
  def authorize(user_id, channel_id, action) do
    request = %{user_id: user_id, channel_id: channel_id, action: action}

    case Application.get_env(:sonimbus_files, :channel_permissions) do
      nil -> Failure.error(:core, :check_channel_access, :missing_configuration)
      adapter -> authorize_result(adapter.check(request))
    end
  end

  defp authorize_result({:ok, true}), do: :ok
  defp authorize_result({:ok, false}), do: {:error, :forbidden}
  defp authorize_result({:error, %Failure{}} = failure), do: failure

  defp authorize_result({:error, :unavailable}),
    do: Failure.error(:core, :check_channel_access, :unavailable)

  defp authorize_result(_result),
    do: Failure.error(:core, :check_channel_access, :invalid_response)
end
