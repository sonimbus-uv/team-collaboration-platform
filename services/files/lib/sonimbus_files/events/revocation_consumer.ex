defmodule SonimbusFiles.Events.RevocationConsumer do
  @moduledoc false

  use Broadway

  alias Broadway.Message
  alias SonimbusFiles.Auth.Revocations
  alias SonimbusFiles.Events.RevocationEvent
  alias SonimbusFiles.Failure

  @queue "files.session-revoked.v1"

  def start_link(url) do
    producer =
      {BroadwayRabbitMQ.Producer,
       queue: @queue,
       connection: url,
       qos: [prefetch_count: 10],
       on_failure: :reject_and_requeue_once}

    Broadway.start_link(__MODULE__,
      name: __MODULE__,
      producer: [module: producer, concurrency: 1],
      processors: [default: [concurrency: 2]]
    )
  end

  @impl true
  def handle_message(_processor, %Message{data: body} = message, _context) do
    case RevocationEvent.decode(body) do
      {:ok, event} -> record_revocation(message, event)
      {:error, failure} -> reject(message, failure, [])
    end
  end

  defp record_revocation(message, event) do
    case Revocations.record(event.session_id, event.expires_at) do
      {:ok, :recorded} -> message
      {:error, failure} -> reject(message, failure, event_id: event.event_id)
    end
  end

  defp reject(message, failure, metadata) do
    Failure.log(failure, metadata)
    Message.failed(message, failure.reason)
  end
end
