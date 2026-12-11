defmodule Core.Concurrency.TaskRaceTest do
  use Core.ConcurrencyCase

  alias Core.Projects.Task, as: TaskRow
  alias Core.Tasks

  setup do
    owner = user_id()
    group = track(group_fixture(owner))
    members = for _ <- 1..5, do: user_id()
    Enum.each(members, &member_fixture(group, &1, :member))
    admins = for _ <- members, do: user_id()
    Enum.each(admins, &member_fixture(group, &1, :admin))
    project = project_fixture(group, owner)
    task = task_fixture(project, owner)
    %{owner: owner, members: members, editors: [owner | admins], task: task}
  end

  test "many updates with the same version: one wins, the rest get the current task", ctx do
    results =
      race(
        for {user, i} <- Enum.with_index(ctx.editors) do
          fn -> Tasks.update_task(ctx.task.id, user, %{"version" => 1, "title" => "T#{i}"}) end
        end
      )

    assert [{:ok, winner}] = Enum.filter(results, &match?({:ok, _}, &1))

    conflicts = Enum.filter(results, &match?({:error, {:version_conflict, _}}, &1))
    assert length(conflicts) == length(results) - 1

    assert Enum.all?(conflicts, fn {:error, {:version_conflict, current}} ->
             current.version == 2
           end)

    assert Repo.get!(TaskRow, ctx.task.id).title == winner.title
    assert Repo.get!(TaskRow, ctx.task.id).version == 2
  end

  test "assigning and changing the status with the same version: one wins", ctx do
    [member | _] = ctx.members

    results =
      race([
        fn ->
          Tasks.assign_task(ctx.task.id, ctx.owner, %{"version" => 1, "assignee_id" => member})
        end,
        fn ->
          Tasks.change_status(ctx.task.id, ctx.owner, %{"version" => 1, "status" => "done"})
        end
      ])

    assert Enum.count(results, &match?({:ok, _}, &1)) == 1
    assert Enum.count(results, &match?({:error, {:version_conflict, _}}, &1)) == 1
    assert Repo.get!(TaskRow, ctx.task.id).version == 2
  end

  test "retrying on conflict loses no update", ctx do
    users = ctx.editors

    update_with_retry = fn user, i ->
      Stream.repeatedly(fn ->
        {:ok, current} = Tasks.get_task(ctx.task.id, user)

        Tasks.update_task(ctx.task.id, user, %{
          "version" => current.version,
          "description" => "#{current.description}|#{i}"
        })
      end)
      |> Enum.find(&match?({:ok, _}, &1))
    end

    race(for {user, i} <- Enum.with_index(users), do: fn -> update_with_retry.(user, i) end)

    final = Repo.get!(TaskRow, ctx.task.id)
    assert final.version == 1 + length(users)

    parts = final.description |> String.split("|", trim: true) |> Enum.sort()
    assert parts == Enum.map(0..(length(users) - 1), &Integer.to_string/1)
  end
end
