defmodule SonimbusFiles.PendingUploads do
  @moduledoc false

  alias SonimbusFiles.Repositories.Attachments
  alias SonimbusFiles.Storage

  def discard(attachment) do
    case Storage.delete(attachment.object_key) do
      :ok -> Attachments.delete(attachment)
      {:error, :not_found} -> Attachments.delete(attachment)
      {:error, _reason} = failure -> failure
    end
  end
end
