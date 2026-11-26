defmodule SonimbusFiles.ChannelPermissions do
  @type action :: :upload_file | :download_file
  @callback check(map()) :: {:ok, boolean()} | {:error, :unavailable}

  @spec authorize(Ecto.UUID.t(), Ecto.UUID.t(), action()) ::
          :ok | {:error, :forbidden | :unavailable}
  def authorize(user_id, channel_id, action) do
    request = %{user_id: user_id, channel_id: channel_id, action: action}

    case Application.get_env(:sonimbus_files, :channel_permissions) do
      nil -> {:error, :unavailable}
      adapter -> authorize_result(adapter.check(request))
    end
  end

  defp authorize_result({:ok, true}), do: :ok
  defp authorize_result({:ok, false}), do: {:error, :forbidden}
  defp authorize_result(_result), do: {:error, :unavailable}
end
