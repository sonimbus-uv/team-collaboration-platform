defmodule CoreWeb.TaskControllerTest do
  use CoreWeb.ConnCase, async: true

  import Core.Fixtures
  import Ecto.Query

  import Phoenix.ChannelTest,
    only: [subscribe_and_join: 3, assert_push: 2, refute_push: 2]

  alias Core.Community.Group
  alias Core.Projects.{Project, Task}
  alias Core.Repo
  alias CoreWeb.UserSocket

  import Core.AccessTokenHelpers

  @endpoint CoreWeb.Endpoint

  setup %{conn: conn} do
    owner = user_id()
    group = group_fixture(owner)
    member = user_id()
    other = user_id()
    member_fixture(group, member, :member)
    member_fixture(group, other, :member)
    project = project_fixture(group, owner)

    %{
      owner: owner,
      member: member,
      other: other,
      group: group,
      project: project,
      admin_conn: authenticate(conn, owner),
      member_conn: authenticate(build_conn(), member),
      other_conn: authenticate(build_conn(), other),
      stranger_conn: authenticate(build_conn(), user_id())
    }
  end

  defp tasks_path(project), do: ~p"/api/v1/projects/#{project.id}/tasks"
  defp task_path(task), do: ~p"/api/v1/tasks/#{task.id}"

  defp join_user_topic(user) do
    {:ok, socket} =
      Phoenix.ChannelTest.connect(UserSocket, %{}, connect_info: %{auth_token: token_for(user)})

    {:ok, _, socket} = subscribe_and_join(socket, "user:#{user}", %{})
    socket
  end

  defp archive_project!(project) do
    Repo.update_all(from(p in Project, where: p.id == ^project.id),
      set: [archived_at: DateTime.utc_now()]
    )
  end

  describe "POST /projects/:id/tasks" do
    test "rejects a new past due date on create and update", ctx do
      yesterday = Core.Projects.Calendar.today!() |> Date.add(-1) |> Date.to_iso8601()

      conn =
        post(ctx.member_conn, tasks_path(ctx.project), %{
          "title" => "Pasada",
          "due_date" => yesterday
        })

      assert %{"errors" => %{"due_date" => ["must be today or later"]}} = json_response(conn, 422)

      task = task_fixture(ctx.project, ctx.member)
      conn = patch(ctx.admin_conn, task_path(task), %{"version" => 1, "due_date" => yesterday})
      assert %{"errors" => %{"due_date" => ["must be today or later"]}} = json_response(conn, 422)
    end

    test "a member creates a pending task assigned to themselves at version 1", ctx do
      due_date = Core.Projects.Calendar.today!() |> Date.to_iso8601()

      conn =
        post(ctx.member_conn, tasks_path(ctx.project), %{
          "title" => "  Escribir pruebas ",
          "description" => "Cobertura",
          "assignee_id" => ctx.other,
          "due_date" => due_date
        })

      member = ctx.member
      project_id = ctx.project.id

      assert %{
               "data" => %{
                 "title" => "Escribir pruebas",
                 "description" => "Cobertura",
                 "due_date" => ^due_date,
                 "status" => "pending",
                 "version" => 1,
                 "assignee_id" => ^member,
                 "status_changed_at" => nil,
                 "created_by" => ^member,
                 "project_id" => ^project_id
               }
             } = json_response(conn, 201)
    end

    test "an admin creates an unassigned task", ctx do
      conn = post(ctx.admin_conn, tasks_path(ctx.project), %{"title" => "Tarea sin asignar"})
      assert %{"data" => %{"assignee_id" => nil}} = json_response(conn, 201)
    end

    test "connected members are told", ctx do
      join_user_topic(ctx.other)

      post(ctx.member_conn, tasks_path(ctx.project), %{"title" => "Aviso"})

      project_id = ctx.project.id
      group_id = ctx.group.id

      assert_push "task.created", %{
        type: "task.created",
        version: 1,
        payload: %{title: "Aviso", project_id: ^project_id, group_id: ^group_id, version: 1}
      }
    end

    test "invalid data is a validation error", ctx do
      for params <- [
            %{},
            %{"title" => ""},
            %{"title" => String.duplicate("a", 201)},
            %{"title" => "Ok", "description" => String.duplicate("a", 2001)},
            %{"title" => "Ok", "due_date" => "pronto"}
          ] do
        conn = post(ctx.member_conn, tasks_path(ctx.project), params)
        assert %{"type" => "/problems/validation-error"} = json_response(conn, 422)
      end
    end

    test "a stranger gets 404", ctx do
      conn = post(ctx.stranger_conn, tasks_path(ctx.project), %{"title" => "X"})
      assert %{"type" => "/problems/not-found"} = json_response(conn, 404)
    end

    test "an archived project or group is read only", ctx do
      archive_project!(ctx.project)

      conn = post(ctx.member_conn, tasks_path(ctx.project), %{"title" => "X"})
      assert %{"type" => "/problems/project-archived"} = json_response(conn, 409)

      active = project_fixture(ctx.group, ctx.owner, %{"name" => "Activo"})

      Repo.update_all(from(g in Group, where: g.id == ^ctx.group.id),
        set: [archived_at: DateTime.utc_now()]
      )

      conn = post(ctx.member_conn, tasks_path(active), %{"title" => "X"})
      assert %{"type" => "/problems/group-archived"} = json_response(conn, 409)
    end
  end

  describe "GET" do
    test "members list and read tasks; strangers do not", ctx do
      first = task_fixture(ctx.project, ctx.member, %{"title" => "Primera"})
      second = task_fixture(ctx.project, ctx.member, %{"title" => "Segunda"})

      conn = get(ctx.other_conn, tasks_path(ctx.project))
      assert %{"data" => [%{"id" => id1}, %{"id" => id2}]} = json_response(conn, 200)
      assert {id1, id2} == {first.id, second.id}

      conn = get(ctx.other_conn, task_path(first))
      assert %{"data" => %{"title" => "Primera"}} = json_response(conn, 200)

      for conn <- [
            get(ctx.stranger_conn, tasks_path(ctx.project)),
            get(ctx.stranger_conn, task_path(first))
          ] do
        assert %{"type" => "/problems/not-found"} = json_response(conn, 404)
      end

      conn = get(ctx.other_conn, "/api/v1/tasks/no-es-uuid")
      assert %{"type" => "/problems/not-found"} = json_response(conn, 404)
    end

    test "tasks of an archived project stay readable", ctx do
      task = task_fixture(ctx.project, ctx.member)
      archive_project!(ctx.project)

      assert json_response(get(ctx.other_conn, tasks_path(ctx.project)), 200)
      assert json_response(get(ctx.other_conn, task_path(task)), 200)
    end
  end

  describe "PATCH /tasks/:id" do
    test "only the current assignee and admins may edit", ctx do
      task = task_fixture(ctx.project, ctx.member)
      attrs = %{"version" => 1, "title" => "Actualizada"}

      assert {:ok, assigned} =
               Core.Tasks.assign_task(task.id, ctx.owner, %{
                 "version" => 1,
                 "assignee_id" => ctx.other
               })

      attrs = %{attrs | "version" => assigned.version}

      assert %{"type" => "/problems/forbidden"} =
               json_response(patch(ctx.member_conn, task_path(task), attrs), 403)

      assert %{"data" => %{"title" => "Actualizada", "version" => 3}} =
               json_response(patch(ctx.other_conn, task_path(task), attrs), 200)
    end

    test "the consulted version is accepted and incremented", ctx do
      task = task_fixture(ctx.project, ctx.member)
      due_date = Core.Projects.Calendar.today!() |> Date.add(1) |> Date.to_iso8601()

      conn = patch(ctx.admin_conn, task_path(task), %{"version" => 1, "title" => "Nuevo título"})
      assert %{"data" => %{"title" => "Nuevo título", "version" => 2}} = json_response(conn, 200)

      conn =
        patch(ctx.admin_conn, task_path(task), %{"version" => 2, "due_date" => due_date})

      assert %{"data" => %{"version" => 3, "due_date" => ^due_date}} = json_response(conn, 200)

      conn = patch(ctx.admin_conn, task_path(task), %{"version" => 3, "due_date" => nil})
      assert %{"data" => %{"version" => 4, "due_date" => nil}} = json_response(conn, 200)
    end

    test "a stale version is a conflict that returns the current task and changes nothing", ctx do
      task = task_fixture(ctx.project, ctx.member)
      patch(ctx.admin_conn, task_path(task), %{"version" => 1, "title" => "Ganó otro"})

      conn = patch(ctx.admin_conn, task_path(task), %{"version" => 1, "title" => "Pisar"})

      assert %{
               "type" => "/problems/version-conflict",
               "current" => %{"title" => "Ganó otro", "version" => 2}
             } = json_response(conn, 409)

      assert Repo.get!(Task, task.id).title == "Ganó otro"
    end

    test "a missing or invalid version is a validation error", ctx do
      task = task_fixture(ctx.project, ctx.member)

      for params <- [%{"title" => "X"}, %{"version" => 0}, %{"version" => "1"}] do
        conn = patch(ctx.admin_conn, task_path(task), params)
        assert %{"type" => "/problems/validation-error"} = json_response(conn, 422)
      end
    end

    test "invalid fields are rejected and the version does not move", ctx do
      task = task_fixture(ctx.project, ctx.member)

      conn = patch(ctx.admin_conn, task_path(task), %{"version" => 1, "title" => ""})
      assert %{"type" => "/problems/validation-error"} = json_response(conn, 422)
      assert Repo.get!(Task, task.id).version == 1
    end

    test "an update without changes keeps the version and emits nothing", ctx do
      task = task_fixture(ctx.project, ctx.member)
      join_user_topic(ctx.other)

      conn = patch(ctx.admin_conn, task_path(task), %{"version" => 1, "title" => task.title})
      assert %{"data" => %{"version" => 1}} = json_response(conn, 200)
      refute_push "task.updated", _
    end

    test "members are told with the new version", ctx do
      task = task_fixture(ctx.project, ctx.member)
      join_user_topic(ctx.other)

      patch(ctx.admin_conn, task_path(task), %{"version" => 1, "title" => "Cambio"})

      task_id = task.id

      assert_push "task.updated", %{
        type: "task.updated",
        version: 1,
        payload: %{id: ^task_id, title: "Cambio", version: 2}
      }
    end

    test "a stranger gets 404 and an archived project rejects the change", ctx do
      task = task_fixture(ctx.project, ctx.member)

      conn = patch(ctx.stranger_conn, task_path(task), %{"version" => 1, "title" => "X"})
      assert %{"type" => "/problems/not-found"} = json_response(conn, 404)

      archive_project!(ctx.project)
      conn = patch(ctx.admin_conn, task_path(task), %{"version" => 1, "title" => "X"})
      assert %{"type" => "/problems/project-archived"} = json_response(conn, 409)
    end
  end

  describe "DELETE /tasks/:id" do
    test "an admin deletes and members are told", ctx do
      task = task_fixture(ctx.project, ctx.member)
      join_user_topic(ctx.other)

      assert response(delete(ctx.admin_conn, task_path(task)), 204)
      refute Repo.get(Task, task.id)

      task_id = task.id

      assert_push "task.deleted", %{
        type: "task.deleted",
        version: 1,
        payload: %{id: ^task_id}
      }
    end

    test "an admin deletes a task created by someone else", ctx do
      task = task_fixture(ctx.project, ctx.member)

      assert response(delete(ctx.admin_conn, task_path(task)), 204)
    end

    test "the creator and the assignee cannot delete the task", ctx do
      task = task_fixture(ctx.project, ctx.member)

      assert {:ok, _task} =
               Core.Tasks.assign_task(task.id, ctx.owner, %{
                 "version" => 1,
                 "assignee_id" => ctx.other
               })

      for conn <- [ctx.member_conn, ctx.other_conn] do
        assert %{"type" => "/problems/forbidden"} =
                 json_response(delete(conn, task_path(task)), 403)
      end

      assert Repo.get(Task, task.id)
    end

    test "a stranger gets 404, a repeated delete 404 and an archived project 409", ctx do
      task = task_fixture(ctx.project, ctx.member)
      other = task_fixture(ctx.project, ctx.member, %{"title" => "Otra"})

      conn = delete(ctx.stranger_conn, task_path(task))
      assert %{"type" => "/problems/not-found"} = json_response(conn, 404)

      assert response(delete(ctx.admin_conn, task_path(task)), 204)
      conn = delete(ctx.admin_conn, task_path(task))
      assert %{"type" => "/problems/not-found"} = json_response(conn, 404)

      archive_project!(ctx.project)
      conn = delete(ctx.admin_conn, task_path(other))
      assert %{"type" => "/problems/project-archived"} = json_response(conn, 409)
    end
  end

  describe "archiving a project with open tasks (CU-25 FA-02)" do
    test "asks for confirmation and then archives", ctx do
      open = task_fixture(ctx.project, ctx.member)
      task_fixture(ctx.project, ctx.member, %{"title" => "Otra"})
      path = ~p"/api/v1/projects/#{ctx.project.id}/finalize"

      conn = post(ctx.admin_conn, path, %{})

      assert %{"type" => "/problems/open-tasks", "errors" => %{"open_tasks" => ["2"]}} =
               json_response(conn, 409)

      assert Repo.get!(Project, ctx.project.id).archived_at == nil

      conn = post(ctx.admin_conn, path, %{"confirm" => true})
      assert %{"data" => %{"archived_at" => archived_at}} = json_response(conn, 200)
      assert is_binary(archived_at)

      conn = patch(ctx.member_conn, task_path(open), %{"version" => 1, "title" => "X"})
      assert %{"type" => "/problems/project-archived"} = json_response(conn, 409)
    end

    test "done tasks do not need confirmation", ctx do
      task = task_fixture(ctx.project, ctx.member)

      Repo.update_all(from(t in Task, where: t.id == ^task.id), set: [status: :done])

      conn = post(ctx.admin_conn, ~p"/api/v1/projects/#{ctx.project.id}/finalize", %{})
      assert json_response(conn, 200)
    end
  end
end
