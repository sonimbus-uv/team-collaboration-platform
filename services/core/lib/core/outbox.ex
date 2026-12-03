defmodule Core.Outbox do
  import Ecto.Query

  alias Core.Outbox.Event
  alias Core.Repo

  def enqueue(type, payload, opts \\ []) when is_binary(type) and is_map(payload) do
    Repo.insert(%Event{
      type: type,
      version: Keyword.get(opts, :version, 1),
      correlation_id: Keyword.get(opts, :correlation_id),
      payload: payload
    })
  end

  def pending(limit \\ 100) when is_integer(limit) and limit > 0 do
    Repo.all(
      from e in Event,
        where: is_nil(e.published_at),
        order_by: [asc: e.occurred_at, asc: e.event_id],
        limit: ^limit
    )
  end

  def mark_published(event_id, at \\ DateTime.utc_now()) do
    {count, _} =
      Repo.update_all(
        from(e in Event, where: e.event_id == ^event_id and is_nil(e.published_at)),
        set: [published_at: at]
      )

    if count == 1, do: :ok, else: {:error, :not_pending}
  end

  def envelope(%Event{} = event) do
    %{
      type: event.type,
      version: event.version,
      event_id: event.event_id,
      occurred_at: event.occurred_at,
      correlation_id: event.correlation_id,
      payload: event.payload
    }
  end

  def publisher_enabled? do
    :core |> Application.get_env(__MODULE__, []) |> Keyword.get(:publisher, false) == true
  end
end
