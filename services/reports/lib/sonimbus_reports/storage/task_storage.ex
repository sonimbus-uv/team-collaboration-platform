defmodule SonimbusReports.TaskStorage do
  @moduledoc "Persists task snapshots and reads historical reporting projections."

  import Ecto.Query

  alias SonimbusReports.{Repo, StorageError}
  alias __MODULE__.{Baseline, BaselineItem, Event}

  def baseline(group_id) do
    {:ok, Repo.get(Baseline, group_id)}
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      StorageError.unavailable(:read_task_baseline, error, __STACKTRACE__)
  end

  def record_baseline(baseline, items) do
    Repo.transaction(fn -> insert_baseline(baseline, items) end)
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      StorageError.unavailable(:record_task_baseline, error, __STACKTRACE__)
  end

  def record_event(event) do
    case Repo.insert_all(Event, [event], on_conflict: :nothing) do
      {0, _} -> {:ok, :duplicate}
      {1, _} -> {:ok, :recorded}
    end
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      StorageError.unavailable(:record_task_event, error, __STACKTRACE__)
  end

  def state_counts(baseline, until_at) do
    query =
      from(state in subquery(latest_states(baseline, until_at)),
        where: state.active,
        group_by: state.status,
        select: {state.status, count()}
      )

    {:ok, query |> Repo.all() |> Map.new()}
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      StorageError.unavailable(:read_task_state_counts, error, __STACKTRACE__)
  end

  def actor_counts(baseline, from_at, until_at) do
    query =
      from(event in changes(baseline, until_at),
        where: event.occurred_at >= ^from_at and event.operation in ["created", "status_changed"],
        group_by: [event.actor_id, event.operation],
        select: {{event.actor_id, event.operation}, count()}
      )

    {:ok, query |> Repo.all() |> Map.new()}
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      StorageError.unavailable(:read_task_actor_counts, error, __STACKTRACE__)
  end

  defp insert_baseline(baseline, items) do
    case Repo.insert_all(Baseline, [baseline], on_conflict: :nothing) do
      {1, _} ->
        items
        |> Enum.chunk_every(1_000)
        |> Enum.each(fn chunk -> Repo.insert_all(BaselineItem, chunk) end)

        :recorded

      {0, _} ->
        if Repo.get!(Baseline, baseline.group_id).event_id == baseline.event_id do
          :duplicate
        else
          Repo.rollback(:invalid_event)
        end
    end
  end

  defp latest_states(baseline, until_at) do
    baseline_items =
      from(item in BaselineItem,
        where: item.group_id == ^baseline.group_id,
        select: %{task_id: item.task_id, version: item.version, status: item.status, active: true}
      )

    updated_items =
      from(event in changes(baseline, until_at),
        select: %{
          task_id: event.task_id,
          version: event.version,
          status: event.status,
          active: event.operation not in ["deleted", "archived"]
        }
      )

    states = union_all(baseline_items, ^updated_items)

    from(state in subquery(states),
      distinct: state.task_id,
      order_by: [desc: state.version],
      select: %{status: state.status, active: state.active}
    )
  end

  defp changes(baseline, until_at) do
    from(event in Event,
      where:
        event.group_id == ^baseline.group_id and event.occurred_at > ^baseline.observed_at and
          event.occurred_at < ^until_at
    )
  end
end

defmodule SonimbusReports.TaskStorage.Baseline do
  use Ecto.Schema

  @schema_prefix "reports"
  @primary_key {:group_id, Ecto.UUID, []}
  schema "task_report_baselines" do
    field(:event_id, Ecto.UUID)
    field(:observed_at, :utc_datetime_usec)
  end
end

defmodule SonimbusReports.TaskStorage.BaselineItem do
  use Ecto.Schema

  @schema_prefix "reports"
  @primary_key false
  schema "task_report_baseline_items" do
    field(:group_id, Ecto.UUID, primary_key: true)
    field(:task_id, Ecto.UUID, primary_key: true)
    field(:version, :integer)
    field(:status, :string)
  end
end

defmodule SonimbusReports.TaskStorage.Event do
  use Ecto.Schema

  @schema_prefix "reports"
  @primary_key {:event_id, Ecto.UUID, []}
  schema "task_report_events" do
    field(:group_id, Ecto.UUID)
    field(:task_id, Ecto.UUID)
    field(:actor_id, Ecto.UUID)
    field(:version, :integer)
    field(:operation, :string)
    field(:status, :string)
    field(:occurred_at, :utc_datetime_usec)
  end
end
