defmodule SonimbusFiles.Attachments.AttachmentLookup do
  @moduledoc false

  alias SonimbusFiles.Persistence.Attachments

  def check_for_message(file_id, channel_id, author_id) do
    case Attachments.ready_for_message(file_id, channel_id, author_id) do
      {:ok, nil} -> {:ok, %{allowed: false}}
      {:ok, attributes} -> {:ok, Map.put(attributes, :allowed, true)}
      {:error, _reason} = failure -> failure
    end
  end
end
