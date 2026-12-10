defmodule SonimbusReports.MessageStorage do
  @moduledoc "Persists the message event ledger and daily aggregates."

  import Ecto.Query

  alias SonimbusReports.{Repo, StorageError}
  alias __MODULE__.{Collection, DailyCount, Event}

  def collection do
    {:ok, Repo.get(Collection, 1)}
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      StorageError.unavailable(:read_collection, error, __STACKTRACE__)
  end

  def start_collection(started_at, zone) do
    case Repo.insert_all(Collection, [%{id: 1, started_at: started_at, time_zone: zone}],
           on_conflict: :nothing,
           conflict_target: [:id]
         ) do
      {1, _} -> :ok
      {0, _} -> {:error, :already_started}
    end
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      StorageError.unavailable(:start_collection, error, __STACKTRACE__)
  end

  def counts(group_id, first, last) do
    counts =
      from(count in DailyCount,
        where: count.group_id == ^group_id and count.day >= ^first and count.day <= ^last,
        select: {count.day, count.count}
      )
      |> Repo.all()
      |> Map.new()

    {:ok, counts}
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      StorageError.unavailable(:read_message_counts, error, __STACKTRACE__)
  end

  def record(event, day) do
    Repo.transaction(fn -> insert_event(event, day) end)
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      StorageError.unavailable(:record_message_event, error, __STACKTRACE__)
  end

  defp insert_event(event, day) do
    case Repo.insert_all(Event, [event],
           on_conflict: :nothing,
           conflict_target: [:event_id]
         ) do
      {0, _} ->
        :duplicate

      {1, _} ->
        Repo.insert_all(DailyCount, [%{group_id: event.group_id, day: day, count: 1}],
          on_conflict: [inc: [count: 1]],
          conflict_target: [:group_id, :day]
        )

        :recorded
    end
  end

  def author_counts(group_id, first, last) do
    counts =
      from(event in Event,
        where:
          event.group_id == ^group_id and event.occurred_at >= ^first and
            event.occurred_at < ^last,
        group_by: event.author_id,
        select: {event.author_id, count()}
      )
      |> Repo.all()

    {:ok, Map.new(counts)}
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      StorageError.unavailable(:read_message_author_counts, error, __STACKTRACE__)
  end
end

defmodule SonimbusReports.MessageStorage.Collection do
  use Ecto.Schema

  @schema_prefix "reports"
  @primary_key {:id, :integer, []}
  schema "message_collection" do
    field(:started_at, :utc_datetime_usec)
    field(:time_zone, :string)
  end
end

defmodule SonimbusReports.MessageStorage.Event do
  use Ecto.Schema

  @schema_prefix "reports"
  @primary_key {:event_id, Ecto.UUID, []}
  schema "message_events" do
    field(:message_id, Ecto.UUID)
    field(:group_id, Ecto.UUID)
    field(:author_id, Ecto.UUID)
    field(:occurred_at, :utc_datetime_usec)
  end
end

defmodule SonimbusReports.MessageStorage.DailyCount do
  use Ecto.Schema

  @schema_prefix "reports"
  @primary_key false
  schema "daily_messages" do
    field(:group_id, Ecto.UUID, primary_key: true)
    field(:day, :date, primary_key: true)
    field(:count, :integer)
  end
end
