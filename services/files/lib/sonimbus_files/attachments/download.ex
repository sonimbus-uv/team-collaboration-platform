defmodule SonimbusFiles.Attachments.Download do
  @moduledoc false

  alias SonimbusFiles.{ChannelPermissions, Failure}
  alias SonimbusFiles.Integrations.Storage
  alias SonimbusFiles.Persistence.Attachments

  def fetch(file_id, user_id) do
    with {:ok, attachment} <- Attachments.fetch(file_id),
         :ok <- ChannelPermissions.authorize(user_id, attachment.channel_id, :download_file),
         :ready <- attachment.status,
         {:ok, contents} <- read_object(attachment) do
      {:ok, attachment.original_name, contents}
    else
      :pending -> {:error, :not_found}
      {:error, %Failure{} = failure} -> {:error, %{failure | attachment_id: file_id}}
      {:error, _reason} = failure -> failure
    end
  end

  defp read_object(attachment) do
    case Storage.get(attachment.object_key) do
      {:ok, contents} when is_binary(contents) and byte_size(contents) == attachment.size_bytes ->
        {:ok, contents}

      {:ok, _contents} ->
        Failure.error(:object_storage, :read_attachment, :size_mismatch)

      {:error, :not_found} ->
        Failure.error(:object_storage, :read_attachment, :missing_object)

      {:error, _reason} = failure ->
        failure
    end
  end
end
