defmodule SonimbusFiles.Download do
  alias SonimbusFiles.{Attachment, ChannelPermissions, Repo, Storage}

  def fetch(file_id, user_id) do
    with %Attachment{} = attachment <- Repo.get(Attachment, file_id),
         :ok <- ChannelPermissions.authorize(user_id, attachment.channel_id, :download_file),
         :ready <- attachment.status,
         {:ok, contents} <- read_object(attachment) do
      {:ok, attachment.original_name, contents}
    else
      state when state in [nil, :pending] -> {:error, :not_found}
      {:error, _reason} = failure -> failure
    end
  rescue
    DBConnection.ConnectionError -> {:error, :unavailable}
  end

  defp read_object(attachment) do
    case Storage.get(attachment.object_key) do
      {:ok, contents} when byte_size(contents) == attachment.size_bytes -> {:ok, contents}
      _failure -> {:error, :unavailable}
    end
  end
end
