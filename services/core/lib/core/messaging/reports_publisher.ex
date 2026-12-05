defmodule Core.Messaging.ReportsPublisher do
  @moduledoc "Relays committed message events from ScyllaDB to RabbitMQ."

  use GenServer

  require Logger

  alias Core.Messaging.ReportsOutbox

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
    case publish_pending(broker) do
      {:ok, broker} ->
        schedule(@poll_ms)
        {:noreply, broker}

      {:error, broker} ->
        disconnect(broker)
        Logger.warning("Reports event publication failed; pending events were retained")
        schedule(@retry_ms)
        {:noreply, nil}
    end
  end

  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{monitor: ref} = broker) do
    disconnect(broker)
    {:noreply, nil}
  end

  def handle_info({:basic_return, _payload, _metadata}, broker), do: {:noreply, broker}

  defp publish_pending(broker) do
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

      {:error, _reason} ->
        {:error, broker}
    end
  end

  defp relay(row, shard, {:ok, broker}) do
    case ReportsOutbox.ready_payload(row) do
      :pending -> {:cont, {:ok, broker}}
      {:ok, payload} -> deliver(payload, row["event_id"], shard, broker)
      {:error, _reason} -> {:halt, {:error, broker}}
    end
  end

  defp deliver(payload, event_id, shard, broker) do
    case connect(broker) do
      {:ok, connected} ->
        with :ok <- publish(connected.channel, event_id, payload),
             :ok <- ReportsOutbox.remove(shard, event_id) do
          {:cont, {:ok, connected}}
        else
          _ -> {:halt, {:error, connected}}
        end

      :error ->
        {:halt, {:error, broker}}
    end
  end

  defp connect(%{} = broker), do: {:ok, broker}

  defp connect(nil) do
    url = Application.fetch_env!(:core, __MODULE__)

    case AMQP.Connection.open(url) do
      {:ok, connection} -> open_channel(connection)
      {:error, _reason} -> :error
    end
  end

  defp open_channel(connection) do
    with {:ok, channel} <- AMQP.Channel.open(connection),
         :ok <- AMQP.Confirm.select(channel),
         :ok <- AMQP.Basic.return(channel, self()) do
      {:ok, %{connection: connection, channel: channel, monitor: Process.monitor(channel.pid)}}
    else
      _ ->
        close(connection)
        :error
    end
  end

  defp publish(channel, event_id, payload) do
    with :ok <-
           AMQP.Basic.publish(channel, @exchange, @routing_key, payload,
             content_type: "application/json",
             mandatory: true,
             message_id: event_id,
             persistent: true
           ),
         true <- AMQP.Confirm.wait_for_confirms(channel, {@confirm_ms, :millisecond}) do
      check_return(event_id)
    else
      _ -> :error
    end
  catch
    :exit, {:noproc, _call} -> :error
    :exit, {:shutdown, _call} -> :error
  end

  defp check_return(event_id) do
    receive do
      {:basic_return, _payload, %{message_id: ^event_id}} -> :error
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
