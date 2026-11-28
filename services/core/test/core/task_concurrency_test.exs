defmodule Core.TaskConcurrencyTest do
  use ExUnit.Case, async: false

  import Core.Fixtures

  alias Core.{Repo, Tasks}
  alias Ecto.Adapters.SQL.Sandbox

  @moduletag :concurrency

  setup do
    Sandbox.mode(Repo, :auto)

    owner = user_id()
    group = group_fixture(owner)
    project = project_fixture(group, owner)
    task = task_fixture(project, owner)

    on_exit(fn ->
      Sandbox.mode(Repo, :auto)
      group_id = Ecto.UUID.dump!(group.id)
      project_id = Ecto.UUID.dump!(project.id)
      Repo.query!("DELETE FROM tasks WHERE project_id = $1", [project_id])
      Repo.query!("DELETE FROM projects WHERE id = $1", [project_id])
      Repo.query!("DELETE FROM group_role_permissions WHERE group_id = $1", [group_id])
      Repo.query!("DELETE FROM group_members WHERE group_id = $1", [group_id])
      Repo.query!("DELETE FROM groups WHERE id = $1", [group_id])
      Sandbox.mode(Repo, :manual)
    end)

    %{owner: owner, task: task}
  end

  test "two updates with the same version: exactly one wins", ctx do
    results =
      [
        Task.async(fn ->
          Tasks.update_task(ctx.task.id, ctx.owner, %{"version" => 1, "title" => "A"})
        end),
        Task.async(fn ->
          Tasks.update_task(ctx.task.id, ctx.owner, %{"version" => 1, "title" => "B"})
        end)
      ]
      |> Task.await_many(10_000)

    assert [{:error, {:version_conflict, current}}, {:ok, winner}] =
             Enum.sort_by(results, &elem(&1, 0))

    assert winner.version == 2
    assert current.version == 2
    assert Repo.get!(Core.Projects.Task, ctx.task.id).title == winner.title
  end
end
