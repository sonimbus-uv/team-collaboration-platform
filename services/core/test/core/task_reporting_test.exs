defmodule Core.TaskReportingTest do
  use Core.DataCase, async: true

  import Core.Fixtures

  alias Core.Projects.Task
  alias Core.TaskReporting.Stream
  alias Core.{Outbox, Projects, TaskReporting, Tasks}

  setup do
    owner = user_id()
    group = group_fixture(owner)
    %{owner: owner, group: group, project: project_fixture(group, owner)}
  end

  test "captures existing tasks once before publishing later changes", context do
    %{owner: owner, group: group, project: project} = context

    {:ok, existing} =
      %Task{project_id: project.id}
      |> Task.create_changeset(%{"title" => "Existing task"}, owner)
      |> Repo.insert()

    assert {:ok, created} = Tasks.create_task(project.id, owner, %{"title" => "New task"})
    assert :ok = TaskReporting.backfill()
    assert [baseline, creation] = reporting_events(group.id)
    assert baseline.type == "task.reporting_baseline"

    assert baseline.payload["tasks"] == [
             %{"task_id" => existing.id, "status" => "pending", "task_version" => 1}
           ]

    assert creation.type == "task.reporting_updated"
    assert creation.payload["task_id"] == created.id
    assert creation.payload["actor_id"] == owner
    assert creation.payload["operation"] == "created"

    assert DateTime.compare(
             timestamp(creation, "occurred_at"),
             timestamp(baseline, "observed_at")
           ) == :gt

    assert :ok = Outbox.mark_published(baseline.event_id)
    assert [^creation] = reporting_events(group.id)
  end

  test "records actual transitions, deletion and project archival", context do
    %{owner: owner, group: group, project: project} = context
    {:ok, removed_task} = Tasks.create_task(project.id, owner, %{"title" => "Deleted"})
    {:ok, task} = Tasks.create_task(project.id, owner, %{"title" => "Completed"})

    assert {:ok, changed} =
             Tasks.change_status(task.id, owner, %{"status" => "done", "version" => task.version})

    assert {:ok, ^changed} =
             Tasks.change_status(task.id, owner, %{
               "status" => "done",
               "version" => changed.version
             })

    assert {:error, {:version_conflict, ^changed}} =
             Tasks.change_status(task.id, owner, %{
               "status" => "pending",
               "version" => task.version
             })

    assert :ok = Tasks.delete_task(removed_task.id, owner)
    assert {:ok, archived_project} = Projects.finalize_project(project.id, owner, %{})

    assert [_baseline, _removed_creation, _task_creation, transition, deletion, archival] =
             reporting_events(group.id)

    assert transition.payload["operation"] == "status_changed"
    assert transition.payload["actor_id"] == owner
    assert transition.payload["status"] == "done"
    assert transition.payload["task_version"] == changed.version
    assert deletion.payload["operation"] == "deleted"
    assert deletion.payload["task_id"] == removed_task.id
    assert deletion.payload["task_version"] == removed_task.version + 1
    assert archival.payload["operation"] == "archived"
    assert archival.payload["task_id"] == task.id
    assert archival.payload["task_version"] == changed.version + 1
    assert timestamp(archival, "occurred_at") == archived_project.archived_at
  end

  test "rolls back the baseline on a failed first mutation", context do
    %{owner: owner, group: group, project: project} = context
    assert {:error, %Ecto.Changeset{}} = Tasks.create_task(project.id, owner, %{})
    assert is_nil(Repo.get(Stream, group.id))
    assert reporting_events(group.id) == []
  end

  defp reporting_events(group_id) do
    TaskReporting.pending()
    |> Enum.filter(&(&1.payload["group_id"] == group_id))
  end

  defp timestamp(event, field) do
    {:ok, timestamp, 0} = DateTime.from_iso8601(event.payload[field])
    timestamp
  end
end
