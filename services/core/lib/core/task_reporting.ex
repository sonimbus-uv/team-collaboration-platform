defmodule Core.TaskReporting do
  import Ecto.Query

  alias Core.Community.Group
  alias Core.Projects.{Project, Task}
  alias Core.TaskReporting.Stream
  alias Core.{Outbox, Repo}

  @baseline_type "task.reporting_baseline"
  @change_type "task.reporting_updated"
  @backfill_page_size 25

  def transact(group_id, operation) do
    Repo.transact(fn ->
      group =
        Repo.one(
          from group in Group,
            where: group.id == ^group_id and is_nil(group.deleted_at),
            lock: "FOR NO KEY UPDATE"
        )

      with %Group{} <- group,
           {:ok, stream} <- get_or_start_stream(group.id) do
        operation.(stream)
      else
        nil -> {:error, :not_found}
        {:error, _reason} = error -> error
      end
    end)
  end

  def backfill do
    group_ids =
      Repo.all(
        from group in Group,
          left_join: stream in Stream,
          on: stream.group_id == group.id,
          where: is_nil(group.deleted_at) and is_nil(stream.group_id),
          order_by: group.id,
          limit: @backfill_page_size,
          select: group.id
      )

    Enum.reduce_while(group_ids, :ok, fn group_id, :ok ->
      case transact(group_id, fn _stream -> {:ok, :initialized} end) do
        {:ok, :initialized} -> {:cont, :ok}
        {:error, :not_found} -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, {group_id, reason}}}
      end
    end)
  end

  def pending do
    Outbox.pending_types([@baseline_type, @change_type], 100)
  end

  def next_event_at(%Stream{last_event_at: last_event_at}) do
    now = DateTime.utc_now()

    if DateTime.after?(now, last_event_at),
      do: now,
      else: DateTime.add(last_event_at, 1, :microsecond)
  end

  def record(_stream, [], _actor_id, _operation, _occurred_at), do: :ok

  def record(stream, tasks, actor_id, operation, occurred_at) do
    Enum.reduce_while(tasks, :ok, fn task, :ok ->
      payload =
        Map.merge(task_state(task), %{
          group_id: stream.group_id,
          actor_id: actor_id,
          operation: operation,
          occurred_at: occurred_at
        })

      case Outbox.enqueue(@change_type, payload) do
        {:ok, _event} -> {:cont, :ok}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
    |> case do
      :ok ->
        stream
        |> Ecto.Changeset.change(last_event_at: occurred_at)
        |> Repo.update()
        |> case do
          {:ok, _stream} -> :ok
          {:error, _reason} = error -> error
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp get_or_start_stream(group_id) do
    case Repo.get(Stream, group_id) do
      %Stream{} = stream -> {:ok, stream}
      nil -> start_stream(group_id)
    end
  end

  defp start_stream(group_id) do
    observed_at = DateTime.utc_now()

    tasks =
      Repo.all(
        from task in Task,
          join: project in Project,
          on: project.id == task.project_id,
          where:
            project.group_id == ^group_id and is_nil(project.archived_at) and
              is_nil(project.deleted_at),
          select: %{task_id: task.id, task_version: task.version, status: task.status}
      )

    with {:ok, _event} <-
           Outbox.enqueue(@baseline_type, %{
             group_id: group_id,
             observed_at: observed_at,
             tasks: tasks
           }) do
      Repo.insert(%Stream{group_id: group_id, last_event_at: observed_at})
    end
  end

  defp task_state(%Task{} = task) do
    %{task_id: task.id, task_version: task.version, status: task.status}
  end
end
