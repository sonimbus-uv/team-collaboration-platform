defmodule Core.Messaging.ReportsPublisher do
  @moduledoc "Relays committed reporting events to RabbitMQ."

  use GenServer

  require Logger

  alias Core.Messaging.ReportsOutbox
  alias Core.{Outbox, TaskReporting}

  @exchange "sonimbus.events"
  @routing_key "message.created"
  @poll_ms 1_000
  @retry_ms 5_000
  @confirm_ms 2_000

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil)

  @impl true
  def init(nil) do
    schedule(0)
    {:ok, nil}
  end

  @impl true
  def handle_info(:publish_pending, broker) do
    {tasks, broker} = poll_source(&publish_tasks/1, broker)
    {messages, broker} = poll_source(&publish_messages/1, broker)
    schedule(if tasks == :ok and messages == :ok, do: @poll_ms, else: @retry_ms)
    {:noreply, broker}
  end

  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{monitor: ref} = broker) do
    disconnect(broker)
    {:noreply, nil}
  end

  def handle_info({:basic_return, _payload, _metadata}, broker), do: {:noreply, broker}

  defp poll_source(publish, broker) do
    case publish.(broker) do
      {:ok, broker} ->
        {:ok, broker}

      {:error, broker} ->
        disconnect(broker)
        {:error, nil}
    end
  end

  defp publish_tasks(broker) do
    case TaskReporting.backfill() do
      :ok ->
        Enum.reduce_while(TaskReporting.pending(), {:ok, broker}, fn event, {:ok, broker} ->
          relay_task(event, broker)
        end)

      {:error, {group_id, reason}} ->
        Logger.warning("Task reporting baseline failed",
          group_id: group_id,
          reason: reason_tag(reason)
        )

        {:error, broker}
    end
  end

  defp relay_task(event, broker) do
    with {:ok, payload} <- Jason.encode(Outbox.envelope(event)) do
      deliver_event(event.type, event.event_id, payload, broker, fn ->
        case Outbox.mark_published(event.event_id) do
          {:error, :not_pending} -> :ok
          :ok -> :ok
        end
      end)
    else
      {:error, reason} -> delivery_failed(event.type, event.event_id, reason, broker)
    end
  end

  defp publish_messages(broker) do
    Enum.reduce_while(ReportsOutbox.shards(), {:ok, broker}, fn shard, {:ok, broker} ->
      case publish_page(shard, nil, broker) do
        {:ok, broker} -> {:cont, {:ok, broker}}
        {:error, broker} -> {:halt, {:error, broker}}
      end
    end)
  end

  defp publish_page(shard, cursor, broker) do
    case ReportsOutbox.pending(shard, cursor) do
      {:ok, rows} ->
        with {:ok, broker} <- Enum.reduce_while(rows, {:ok, broker}, &relay(&1, shard, &2)) do
          if length(rows) == ReportsOutbox.page_size() do
            publish_page(shard, List.last(rows)["event_id"], broker)
          else
            {:ok, broker}
          end
        end

      {:error, reason} ->
        Logger.warning("Reports message outbox read failed",
          operation: :read_message_outbox,
          reason: reason_tag(reason)
        )

        {:error, broker}
    end
  end

  defp relay(row, shard, {:ok, broker}) do
    case ReportsOutbox.ready_payload(row) do
      :pending -> {:cont, {:ok, broker}}
      {:ok, payload} -> deliver(payload, row["event_id"], shard, broker)
      {:error, reason} -> delivery_failed(@routing_key, row["event_id"], reason, broker)
    end
  end

  defp deliver(payload, event_id, shard, broker) do
    deliver_event(@routing_key, event_id, payload, broker, fn ->
      ReportsOutbox.remove(shard, event_id)
    end)
  end

  defp deliver_event(routing_key, event_id, payload, broker, acknowledge) do
    case connect(broker) do
      {:ok, connected} ->
        with :ok <- publish(connected.channel, routing_key, event_id, payload),
             :ok <- acknowledge.() do
          {:cont, {:ok, connected}}
        else
          reason -> delivery_failed(routing_key, event_id, reason, connected)
        end

      {:error, reason} ->
        delivery_failed(routing_key, event_id, reason, broker)
    end
  end

  defp delivery_failed(routing_key, event_id, reason, broker) do
    Logger.warning("Reports event delivery failed",
      event_id: event_id,
      event_type: routing_key,
      reason: reason_tag(reason)
    )

    {:halt, {:error, broker}}
  end

  defp reason_tag(%{__struct__: module}), do: module
  defp reason_tag({:error, reason}), do: reason_tag(reason)
  defp reason_tag({reason, _details}) when is_atom(reason), do: reason
  defp reason_tag(reason) when is_atom(reason), do: reason
  defp reason_tag(_reason), do: :unknown

  defp connect(%{} = broker), do: {:ok, broker}

  defp connect(nil) do
    url = Application.fetch_env!(:core, __MODULE__)

    case AMQP.Connection.open(url) do
      {:ok, connection} -> open_channel(connection)
      {:error, _reason} = error -> error
    end
  end

  defp open_channel(connection) do
    with {:ok, channel} <- AMQP.Channel.open(connection),
         :ok <- AMQP.Confirm.select(channel),
         :ok <- AMQP.Basic.return(channel, self()) do
      {:ok, %{connection: connection, channel: channel, monitor: Process.monitor(channel.pid)}}
    else
      reason ->
        close(connection)
        {:error, {:open_channel, reason}}
    end
  end

  defp publish(channel, routing_key, event_id, payload) do
    with :ok <-
           AMQP.Basic.publish(channel, @exchange, routing_key, payload,
             content_type: "application/json",
             mandatory: true,
             message_id: event_id,
             persistent: true
           ),
         true <- AMQP.Confirm.wait_for_confirms(channel, {@confirm_ms, :millisecond}) do
      check_return(event_id)
    else
      result when result in [false, :timeout] -> {:error, :broker_did_not_confirm}
      {:error, _reason} = error -> error
    end
  catch
    :exit, {:noproc, _call} -> {:error, :channel_closed}
    :exit, {:shutdown, _call} -> {:error, :channel_closed}
  end

  defp check_return(event_id) do
    receive do
      {:basic_return, _payload, %{message_id: ^event_id}} -> {:error, :unroutable}
    after
      0 -> :ok
    end
  end

  defp disconnect(nil), do: :ok

  defp disconnect(%{connection: connection, monitor: monitor}) do
    Process.demonitor(monitor, [:flush])
    close(connection)
  end

  defp close(connection) do
    AMQP.Connection.close(connection)
  catch
    :exit, {:noproc, _call} -> :ok
    :exit, {:shutdown, _call} -> :ok
  end

  defp schedule(delay), do: Process.send_after(self(), :publish_pending, delay)
end
