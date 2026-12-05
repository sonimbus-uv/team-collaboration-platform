defmodule SonimbusFiles.RevocationConsumer do
  use Broadway

  alias Broadway.Message
  alias SonimbusFiles.Auth.Revocations

  @queue "files.session-revoked.v1"
  @size_limit 8_192
  @client_types ~w(desktop mobile)
  @revocation_reasons ~w(logout superseded expired refresh_reuse password_changed admin)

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
    with {:ok, session_id, expiration} <- decode(body),
         {:ok, :recorded} <- Revocations.record(session_id, expiration) do
      message
    else
      {:error, reason} -> Message.failed(message, reason)
    end
  end

  defp decode(body) when is_binary(body) and byte_size(body) <= @size_limit do
    with {:ok,
          %{
            "type" => "session.revoked",
            "version" => 1,
            "event_id" => event_id,
            "occurred_at" => occurred_at,
            "payload" =>
              %{
                "sid" => sid,
                "account_id" => account_id,
                "client_type" => client_type,
                "reason" => reason,
                "revoked_at" => revoked_at,
                "session_expires_at" => expires_at
              } = payload
          } = envelope} <- Jason.decode(body),
         true <- map_size(envelope) == 5 and map_size(payload) == 6,
         true <- client_type in @client_types and reason in @revocation_reasons,
         {:ok, _event_id} <- parse_id(event_id),
         {:ok, session_id} <- parse_id(sid),
         {:ok, _account_id} <- parse_id(account_id),
         {:ok, _occurred_at, 0} <- parse_time(occurred_at),
         {:ok, _revoked_at, 0} <- parse_time(revoked_at),
         {:ok, expiration, 0} <- parse_time(expires_at) do
      {:ok, session_id, expiration}
    else
      _ -> {:error, :invalid_revocation_event}
    end
  end

  defp decode(_body), do: {:error, :invalid_revocation_event}

  defp parse_id(id) when is_binary(id) and byte_size(id) == 36, do: Ecto.UUID.cast(id)
  defp parse_id(_id), do: :error

  defp parse_time(timestamp) when is_binary(timestamp), do: DateTime.from_iso8601(timestamp)
  defp parse_time(_timestamp), do: :error
end
