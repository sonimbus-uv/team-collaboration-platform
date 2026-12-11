defmodule CoreWeb.TaskWorkflowControllerTest do
  use CoreWeb.ConnCase, async: true

  import Core.Fixtures
  import Core.AccessTokenHelpers
  import Ecto.Query

  import Phoenix.ChannelTest,
    only: [subscribe_and_join: 3, assert_push: 2, refute_push: 2]

  alias Core.Projects.{Project, Task}
  alias Core.Repo
  alias CoreWeb.UserSocket

  @endpoint CoreWeb.Endpoint

  setup %{conn: conn} do
    owner = user_id()
    group = group_fixture(owner)
    worker = user_id()
    other = user_id()
    member_fixture(group, worker, :member)
    member_fixture(group, other, :member)
    project = project_fixture(group, owner)
    task = task_fixture(project, owner)

    %{
      owner: owner,
      worker: worker,
      other: other,
      group: group,
      project: project,
      task: task,
      admin_conn: authenticate(conn, owner),
      worker_conn: authenticate(build_conn(), worker),
      other_conn: authenticate(build_conn(), other),
      stranger_conn: authenticate(build_conn(), user_id())
    }
  end

  defp assignee_path(task), do: ~p"/api/v1/tasks/#{task.id}/assignee"
  defp status_path(task), do: ~p"/api/v1/tasks/#{task.id}/status"

  defp join_user_topic(user) do
    {:ok, socket} =
      Phoenix.ChannelTest.connect(UserSocket, %{}, connect_info: %{auth_token: token_for(user)})

    {:ok, _, socket} = subscribe_and_join(socket, "user:#{user}", %{})
    socket
  end

  defp assign!(ctx, user) do
    conn = put(ctx.admin_conn, assignee_path(ctx.task), %{"version" => 1, "assignee_id" => user})
    assert %{"data" => %{"version" => 2}} = json_response(conn, 200)
  end

  describe "PUT /tasks/:id/assignee" do
    test "the admin assigns a member and the version goes up", ctx do
      worker = ctx.worker

      conn =
        put(ctx.admin_conn, assignee_path(ctx.task), %{"version" => 1, "assignee_id" => worker})

      assert %{"data" => %{"assignee_id" => ^worker, "version" => 2}} = json_response(conn, 200)
    end

    test "null removes the assignee", ctx do
      assign!(ctx, ctx.worker)

      conn = put(ctx.admin_conn, assignee_path(ctx.task), %{"version" => 2, "assignee_id" => nil})
      assert %{"data" => %{"assignee_id" => nil, "version" => 3}} = json_response(conn, 200)
    end

    test "someone outside the group or a malformed id is rejected", ctx do
      for assignee <- [user_id(), "no-es-uuid", 7] do
        conn =
          put(ctx.admin_conn, assignee_path(ctx.task), %{
            "version" => 1,
            "assignee_id" => assignee
          })

        assert %{"type" => "/problems/validation-error", "errors" => %{"assignee_id" => [_]}} =
                 json_response(conn, 422)
      end

      conn = put(ctx.admin_conn, assignee_path(ctx.task), %{"version" => 1})
      assert %{"type" => "/problems/validation-error"} = json_response(conn, 422)

      assert Repo.get!(Task, ctx.task.id).version == 1
    end

    test "a stale version is a conflict with the current task", ctx do
      assign!(ctx, ctx.worker)

      conn =
        put(ctx.admin_conn, assignee_path(ctx.task), %{"version" => 1, "assignee_id" => ctx.other})

      worker = ctx.worker

      assert %{
               "type" => "/problems/version-conflict",
               "current" => %{"assignee_id" => ^worker, "version" => 2}
             } = json_response(conn, 409)
    end

    test "only the admin assigns", ctx do
      assert {:ok, _role} =
               Core.Community.update_role_permissions(ctx.group.id, ctx.owner, "member", %{
                 "manage_projects" => true
               })

      for conn <- [ctx.worker_conn, ctx.other_conn] do
        conn = put(conn, assignee_path(ctx.task), %{"version" => 1, "assignee_id" => ctx.other})
        assert %{"type" => "/problems/forbidden"} = json_response(conn, 403)
      end

      conn =
        put(ctx.stranger_conn, assignee_path(ctx.task), %{"version" => 1, "assignee_id" => nil})

      assert %{"type" => "/problems/not-found"} = json_response(conn, 404)
      assert Repo.get!(Task, ctx.task.id).assignee_id == nil
    end

    test "assigning the same person keeps the version and emits nothing", ctx do
      assign!(ctx, ctx.worker)
      join_user_topic(ctx.other)

      conn =
        put(ctx.admin_conn, assignee_path(ctx.task), %{
          "version" => 2,
          "assignee_id" => ctx.worker
        })

      assert %{"data" => %{"version" => 2}} = json_response(conn, 200)
      refute_push "task.updated", _
    end

    test "members are told and an archived project rejects the change", ctx do
      join_user_topic(ctx.other)
      task_id = ctx.task.id
      worker = ctx.worker

      put(ctx.admin_conn, assignee_path(ctx.task), %{"version" => 1, "assignee_id" => worker})

      assert_push "task.updated", %{
        type: "task.updated",
        version: 1,
        payload: %{id: ^task_id, assignee_id: ^worker, version: 2}
      }

      Repo.update_all(from(p in Project, where: p.id == ^ctx.project.id),
        set: [archived_at: DateTime.utc_now()]
      )

      conn = put(ctx.admin_conn, assignee_path(ctx.task), %{"version" => 2, "assignee_id" => nil})
      assert %{"type" => "/problems/project-archived"} = json_response(conn, 409)
    end
  end

  describe "PUT /tasks/:id/status" do
    test "the assignee changes the status and the change date is stored", ctx do
      assign!(ctx, ctx.worker)

      conn =
        put(ctx.worker_conn, status_path(ctx.task), %{"version" => 2, "status" => "in_progress"})

      assert %{"data" => %{"status" => "in_progress", "version" => 3, "status_changed_at" => at}} =
               json_response(conn, 200)

      assert is_binary(at)
      assert Repo.get!(Task, ctx.task.id).status_changed_at
    end

    test "an admin can change the status of any task", ctx do
      conn = put(ctx.admin_conn, status_path(ctx.task), %{"version" => 1, "status" => "done"})
      assert %{"data" => %{"status" => "done", "version" => 2}} = json_response(conn, 200)
    end

    test "a done task can be reopened", ctx do
      put(ctx.admin_conn, status_path(ctx.task), %{"version" => 1, "status" => "done"})
      first = Repo.get!(Task, ctx.task.id).status_changed_at

      conn = put(ctx.admin_conn, status_path(ctx.task), %{"version" => 2, "status" => "pending"})
      assert %{"data" => %{"status" => "pending", "version" => 3}} = json_response(conn, 200)

      assert DateTime.compare(Repo.get!(Task, ctx.task.id).status_changed_at, first) in [:gt, :eq]
    end

    test "other members are rejected, even the creator, and the task stays", ctx do
      ctx = %{ctx | task: task_fixture(ctx.project, ctx.worker)}
      assign!(ctx, ctx.other)

      conn = put(ctx.worker_conn, status_path(ctx.task), %{"version" => 2, "status" => "done"})
      assert %{"type" => "/problems/forbidden"} = json_response(conn, 403)

      conn = put(ctx.stranger_conn, status_path(ctx.task), %{"version" => 2, "status" => "done"})
      assert %{"type" => "/problems/not-found"} = json_response(conn, 404)

      assert Repo.get!(Task, ctx.task.id).status == :pending
    end

    test "invalid status or version is a validation error", ctx do
      for params <- [
            %{"version" => 1, "status" => "terminada"},
            %{"version" => 1},
            %{"status" => "done"},
            %{"version" => 0, "status" => "done"}
          ] do
        conn = put(ctx.admin_conn, status_path(ctx.task), params)
        assert %{"type" => "/problems/validation-error"} = json_response(conn, 422)
      end
    end

    test "a stale version is a conflict with the current task", ctx do
      put(ctx.admin_conn, status_path(ctx.task), %{"version" => 1, "status" => "in_progress"})

      conn = put(ctx.admin_conn, status_path(ctx.task), %{"version" => 1, "status" => "done"})

      assert %{
               "type" => "/problems/version-conflict",
               "current" => %{"status" => "in_progress", "version" => 2}
             } = json_response(conn, 409)
    end

    test "the same status keeps the version and emits nothing", ctx do
      join_user_topic(ctx.other)

      conn = put(ctx.admin_conn, status_path(ctx.task), %{"version" => 1, "status" => "pending"})
      assert %{"data" => %{"version" => 1, "status_changed_at" => nil}} = json_response(conn, 200)
      refute_push "task.updated", _
    end

    test "members are told", ctx do
      join_user_topic(ctx.other)
      task_id = ctx.task.id

      put(ctx.admin_conn, status_path(ctx.task), %{"version" => 1, "status" => "done"})

      assert_push "task.updated", %{
        payload: %{id: ^task_id, status: :done, version: 2}
      }
    end
  end
end
