defmodule Core.Messaging.ReportsOutbox do
  @moduledoc "Stores message events in the same logged ScyllaDB batch as the message."

  alias Core.Messaging.TimeUUID
  alias Core.Scylla

  @shards 0..7
  @insert "INSERT INTO reports_message_outbox (shard, event_id, payload) VALUES (?, ?, ?)"
  @select "SELECT event_id, payload FROM reports_message_outbox WHERE shard = ? LIMIT 16"
  @delete "DELETE FROM reports_message_outbox WHERE shard = ? AND event_id = ?"

  def store(statement, params, group_id, message_id, author_id) do
    if Application.get_env(:core, Core.Messaging.ReportsPublisher) do
      {:ok, occurred_at} = TimeUUID.to_datetime(message_id)

      envelope =
        Jason.encode!(%{
          type: "message.created",
          version: 1,
          event_id: message_id,
          payload: %{
            message_id: message_id,
            group_id: group_id,
            author_id: author_id,
            occurred_at: DateTime.to_iso8601(occurred_at)
          }
        })

      shard = :erlang.phash2(message_id, Range.size(@shards))
      Scylla.logged_batch([{statement, params}, {@insert, [shard, message_id, envelope]}])
    else
      Scylla.execute(statement, params)
    end
  end

  def shards, do: @shards

  def pending(shard) do
    with {:ok, result} <- Scylla.execute(@select, [shard]) do
      {:ok, Scylla.rows(result)}
    end
  end

  def remove(shard, event_id) do
    with {:ok, _result} <- Scylla.execute(@delete, [shard, event_id]), do: :ok
  end
end
