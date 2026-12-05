defmodule Core.Messaging.ReportsOutbox do
  @moduledoc "Persists reporting events before message writes and checks the committed row before publishing."

  alias Core.Messaging.TimeUUID
  alias Core.Scylla

  @shards 0..7
  @insert "INSERT INTO reports_message_outbox (shard, event_id, payload) VALUES (?, ?, ?)"
  @page_size 16
  @select "SELECT event_id, payload FROM reports_message_outbox WHERE shard = ? LIMIT #{@page_size}"
  @select_after "SELECT event_id, payload FROM reports_message_outbox WHERE shard = ? AND event_id > ? LIMIT #{@page_size}"
  @message "SELECT message_id FROM messages_by_channel WHERE channel_id = ? AND bucket = ? AND message_id = ?"
  @delete "DELETE FROM reports_message_outbox WHERE shard = ? AND event_id = ?"

  def prepare(attachment) do
    if Application.get_env(:core, Core.Messaging.ReportsPublisher) do
      id = attachment.message_id
      shard = :erlang.phash2(id, Range.size(@shards))
      with {:ok, _} <- Scylla.execute(@insert, [shard, id, entry(attachment)]), do: :ok
    else
      :ok
    end
  end

  def shards, do: @shards
  def page_size, do: @page_size

  def pending(shard, cursor \\ nil)
  def pending(shard, nil), do: query(@select, [shard])
  def pending(shard, cursor), do: query(@select_after, [shard, cursor])

  defp query(statement, params) do
    with {:ok, result} <- Scylla.execute(statement, params) do
      {:ok, Scylla.rows(result)}
    end
  end

  def ready_payload(%{"event_id" => id, "payload" => payload}) do
    case Jason.decode(payload) do
      {:ok, %{"channel_id" => channel, "bucket" => bucket, "event" => envelope}} ->
        with {:ok, result} <- Scylla.execute(@message, [channel, bucket, id]) do
          if Scylla.rows(result) == [], do: :pending, else: {:ok, Jason.encode!(envelope)}
        end

      {:ok, %{"type" => "message.created"}} ->
        {:ok, payload}

      _ ->
        {:error, :invalid_outbox_entry}
    end
  end

  def remove(shard, event_id) do
    with {:ok, _result} <- Scylla.execute(@delete, [shard, event_id]), do: :ok
  end

  defp entry(attachment) do
    id = attachment.message_id
    {:ok, occurred_at} = TimeUUID.to_datetime(id)

    Jason.encode!(%{
      channel_id: attachment.channel_id,
      bucket: attachment.bucket,
      event: %{
        type: "message.created",
        version: 1,
        event_id: id,
        payload: %{
          message_id: id,
          group_id: attachment.group_id,
          author_id: attachment.author_id,
          occurred_at: DateTime.to_iso8601(occurred_at)
        }
      }
    })
  end
end
