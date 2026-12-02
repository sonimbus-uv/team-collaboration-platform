defmodule Core.Events do
  import Ecto.Query

  alias Core.Events.{Envelope, Handlers, ProcessedEvent}
  alias Core.Repo

  @retention_days 30

  def apply_body(body) do
    with {:ok, envelope} <- Envelope.decode(body) do
      process(envelope)
    end
  end

  def process(%{event_id: event_id, type: type, payload: payload}) do
    Repo.transact(fn ->
      row = %{event_id: event_id, type: type, processed_at: DateTime.utc_now()}

      case Repo.insert_all(ProcessedEvent, [row],
             on_conflict: :nothing,
             conflict_target: :event_id
           ) do
        {0, _} ->
          {:ok, :duplicate}

        {1, _} ->
          with :ok <- Handlers.handle(type, payload), do: {:ok, :applied}
      end
    end)
  end

  def purge_processed(days \\ @retention_days) when is_integer(days) and days > 0 do
    cutoff = DateTime.add(DateTime.utc_now(), -days * 86_400, :second)

    {count, _} = Repo.delete_all(from p in ProcessedEvent, where: p.processed_at < ^cutoff)
    count
  end
end
