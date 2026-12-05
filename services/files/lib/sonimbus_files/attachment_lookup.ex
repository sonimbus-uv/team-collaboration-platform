defmodule SonimbusFiles.AttachmentLookup do
  import Ecto.Query, only: [from: 2]

  require Logger

  alias SonimbusFiles.{Attachment, Repo}

  def ready_for_message(file_id, channel_id, author_id) do
    details =
      Repo.one(
        from attachment in Attachment,
          where:
            attachment.id == ^file_id and attachment.channel_id == ^channel_id and
              attachment.uploader_id == ^author_id and attachment.status == :ready,
          select: %{
            filename: attachment.original_name,
            media_type: attachment.media_type,
            size_bytes: attachment.size_bytes
          }
      )

    {:ok, details}
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      Logger.warning("Files could not validate the attachment: #{inspect(error.__struct__)}")
      {:error, :unavailable}
  end
end
