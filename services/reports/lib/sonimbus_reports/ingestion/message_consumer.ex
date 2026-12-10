defmodule SonimbusReports.MessageConsumer do
  @moduledoc "Ingests RabbitMQ reporting events and acknowledges committed deliveries."

  use Broadway

  require Logger

  alias Broadway.Message
  alias SonimbusReports.{Messages, Tasks}

  @exchange "sonimbus.events"
  @queue "reports.messages.v1"
  @dead_letters "reports.dead_letters"
  @routing_keys ~w(message.created task.reporting_baseline task.reporting_updated)

  def start_link(connection) do
    Broadway.start_link(__MODULE__,
      name: __MODULE__,
      producer: [
        module: {BroadwayRabbitMQ.Producer, producer_options(connection)},
        concurrency: 1
      ],
      processors: [default: [concurrency: 4]]
    )
  end

  @impl true
  def handle_message(_processor, message, _context) do
    with {:ok, envelope} <- Jason.decode(message.data),
         {:ok, _result} <- ingest(envelope) do
      message
    else
      {:error, %Jason.DecodeError{}} -> reject(message, :invalid_json)
      {:error, :invalid_event} -> reject(message, :invalid_event)
      {:error, reason} -> retry(message, reason)
    end
  end

  defp ingest(%{"type" => type} = event)
       when type in ["task.reporting_updated", "task.reporting_baseline"],
       do: Tasks.ingest(event)

  defp ingest(event), do: Messages.ingest(event)

  defp producer_options(connection) do
    [
      connection: connection,
      queue: @queue,
      qos: [prefetch_count: 16],
      on_success: :ack,
      on_failure: :reject_and_requeue
    ] ++ topology_options()
  end

  defp topology_options do
    if Application.get_env(:sonimbus_reports, :amqp_managed_topology, false) do
      []
    else
      [
        declare: [durable: true, arguments: [{"x-dead-letter-exchange", :longstr, @dead_letters}]],
        bindings: Enum.map(@routing_keys, &{@exchange, routing_key: &1}),
        after_connect: &declare_exchanges/1
      ]
    end
  end

  defp declare_exchanges(channel) do
    with :ok <- AMQP.Exchange.topic(channel, @exchange, durable: true),
         :ok <- AMQP.Exchange.fanout(channel, @dead_letters, durable: true),
         {:ok, _queue} <- AMQP.Queue.declare(channel, "reports.messages.failed", durable: true) do
      AMQP.Queue.bind(channel, "reports.messages.failed", @dead_letters)
    end
  end

  defp reject(message, reason) do
    Logger.warning("Reports rejected an event",
      operation: :consume_report_event,
      error_type: reason
    )

    message
    |> Message.configure_ack(on_failure: :reject)
    |> Message.failed(reason)
  end

  defp retry(message, reason) do
    Logger.warning("Reports will retry an event",
      operation: :consume_report_event,
      error_type: reason
    )

    Process.sleep(1_000)
    Message.failed(message, reason)
  end
end
