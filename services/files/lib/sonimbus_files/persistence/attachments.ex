defmodule SonimbusFiles.Persistence.Attachments do
  @moduledoc false

  import Ecto.Query

  alias SonimbusFiles.Failure
  alias SonimbusFiles.Persistence.{Attachment, Repo}

  def fetch(file_id) do
    Repo.with_failure_context(:fetch_attachment, fn ->
      case Repo.get(Attachment, file_id) do
        nil -> {:error, :not_found}
        attachment -> {:ok, attachment}
      end
    end)
  end

  def insert_pending(attributes) do
    Repo.with_failure_context(:insert_pending_attachment, fn ->
      %Attachment{}
      |> struct!(attributes)
      |> Repo.insert()
      |> write_result(:insert_pending_attachment)
    end)
  end

  def mark_ready(attachment) do
    Repo.with_failure_context(:mark_attachment_ready, fn ->
      attachment
      |> Ecto.Changeset.change(status: :ready)
      |> Repo.update()
      |> write_result(:mark_attachment_ready)
    end)
  end

  def delete(attachment) do
    Repo.with_failure_context(:delete_pending_attachment, fn ->
      attachment |> Repo.delete() |> write_result(:delete_pending_attachment)
    end)
  end

  def ready_for_message(file_id, channel_id, author_id) do
    Repo.with_failure_context(:lookup_message_attachment, fn ->
      query =
        from attachment in Attachment,
          where:
            attachment.id == ^file_id and attachment.channel_id == ^channel_id and
              attachment.uploader_id == ^author_id and attachment.status == :ready,
          select: %{
            filename: attachment.original_name,
            media_type: attachment.media_type,
            size_bytes: attachment.size_bytes
          }

      {:ok, Repo.one(query)}
    end)
  end

  def expired_pending_ids(cutoff, batch_size) do
    Repo.with_failure_context(:list_expired_attachments, fn ->
      query =
        from attachment in expired_pending(cutoff),
          order_by: [asc: attachment.inserted_at, asc: attachment.id],
          limit: ^batch_size,
          select: attachment.id

      {:ok, Repo.all(query)}
    end)
  end

  def with_expired_pending_lock(attachment_id, cutoff, discard) do
    query =
      from attachment in expired_pending(cutoff),
        where: attachment.id == ^attachment_id,
        lock: "FOR UPDATE SKIP LOCKED"

    Repo.with_failure_context(:lock_expired_attachment, fn ->
      Repo.transact(fn -> discard_if_locked(query, discard) end)
    end)
  end

  defp discard_if_locked(query, discard) do
    case Repo.one(query) do
      nil -> {:ok, :skipped}
      attachment -> discard.(attachment)
    end
  end

  defp expired_pending(cutoff) do
    from attachment in Attachment,
      where: attachment.status == :pending and attachment.inserted_at < ^cutoff
  end

  defp write_result({:ok, _attachment} = result, _operation), do: result

  defp write_result({:error, %Ecto.Changeset{}}, operation) do
    Failure.error(:postgres, operation, :rejected_changeset)
  end
end
