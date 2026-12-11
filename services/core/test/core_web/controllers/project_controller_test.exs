defmodule CoreWeb.ProjectControllerTest do
  use CoreWeb.ConnCase, async: true

  import Core.Fixtures
  import Ecto.Query

  alias Core.Community.Group
  alias Core.Outbox.Event
  alias Core.Projects
  alias Core.Projects.Calendar
  alias Core.Projects.Project
  alias Core.Repo

  setup %{conn: conn} do
    owner = user_id()
    group = group_fixture(owner)
    member = user_id()
    moderator = user_id()
    member_fixture(group, member, :member)
    member_fixture(group, moderator, :moderator)

    %{
      owner: owner,
      group: group,
      admin_conn: authenticate(conn, owner),
      member_conn: authenticate(build_conn(), member),
      moderator_conn: authenticate(build_conn(), moderator),
      stranger_conn: authenticate(build_conn(), user_id())
    }
  end

  defp projects_path(ctx), do: ~p"/api/v1/groups/#{ctx.group.id}/projects"
  defp project_path(project), do: ~p"/api/v1/projects/#{project.id}"
  defp archive_path(project), do: ~p"/api/v1/projects/#{project.id}/finalize"

  describe "project lifecycle" do
    test "manual finalization with unfinished tasks requires confirmation", ctx do
      project = project_fixture(ctx.group, ctx.owner)
      task_fixture(project, ctx.owner)
      path = ~p"/api/v1/projects/#{project.id}/finalize"

      assert %{"type" => "/problems/open-tasks"} =
               json_response(post(ctx.admin_conn, path, %{}), 409)

      assert %{"data" => %{"finalized_at" => finalized_at}} =
               json_response(post(ctx.admin_conn, path, %{"confirm" => true}), 200)

      assert is_binary(finalized_at)
      assert %{"data" => []} = json_response(get(ctx.member_conn, projects_path(ctx)), 200)

      project_id = project.id

      assert %{"data" => [%{"id" => ^project_id}]} =
               json_response(get(ctx.member_conn, projects_path(ctx) <> "?status=finalized"), 200)
    end

    test "deleted projects and tasks are inaccessible until restored under an available name",
         ctx do
      project = project_fixture(ctx.group, ctx.owner, %{"target_date" => Calendar.today!()})
      task = task_fixture(project, ctx.owner)
      project_id = project.id
      restore = ~p"/api/v1/projects/#{project_id}/restore"

      assert response(delete(ctx.admin_conn, project_path(project)), 204) == ""
      assert response(get(ctx.member_conn, project_path(project)), 404)
      assert response(get(ctx.member_conn, ~p"/api/v1/projects/#{project_id}/tasks"), 404)
      assert response(get(ctx.member_conn, ~p"/api/v1/tasks/#{task.id}"), 404)
      assert response(get(ctx.member_conn, projects_path(ctx) <> "?status=trash"), 403)

      assert %{"data" => [%{"id" => ^project_id, "deleted_at" => deleted_at}]} =
               json_response(get(ctx.admin_conn, projects_path(ctx) <> "?status=trash"), 200)

      assert is_binary(deleted_at)
      project_fixture(ctx.group, ctx.owner, %{"name" => project.name})

      assert %{"type" => "/problems/conflict"} =
               json_response(post(ctx.admin_conn, restore, %{}), 409)

      assert %{
               "data" => %{
                 "id" => ^project_id,
                 "name" => "Proyecto restaurado",
                 "target_date" => nil,
                 "finalized_at" => nil,
                 "deleted_at" => nil
               }
             } =
               json_response(
                 post(ctx.admin_conn, restore, %{"name" => "Proyecto restaurado"}),
                 200
               )

      assert %{"data" => [%{"id" => task_id}]} =
               json_response(get(ctx.member_conn, ~p"/api/v1/projects/#{project_id}/tasks"), 200)

      assert task_id == task.id
      assert ["created", "deleted", "restored"] == reporting_operations(task.id)
    end

    test "automatic finalization starts after the target date and emits a single transition",
         ctx do
      today = Calendar.today!()
      overdue = project_fixture(ctx.group, ctx.owner, %{"name" => "Vencido"})
      overdue |> Ecto.Changeset.change(target_date: Date.add(today, -1)) |> Repo.update!()

      due_today =
        project_fixture(ctx.group, ctx.owner, %{
          "name" => "Vence hoy",
          "target_date" => today
        })

      task = task_fixture(overdue, ctx.owner)
      overdue_id = overdue.id

      assert [{^overdue_id, {:ok, %Project{archived_at: %DateTime{}}}}] =
               Projects.finalize_due_projects(today, 100)

      assert Repo.get!(Project, due_today.id).archived_at == nil
      assert Projects.finalize_due_projects(today, 100) == []
      assert ["created", "archived"] == reporting_operations(task.id)
    end
  end

  defp reporting_operations(task_id) do
    Repo.all(
      from event in Event,
        where: event.type == "task.reporting_updated",
        where: fragment("?->>'task_id'", event.payload) == ^task_id,
        order_by: event.occurred_at,
        select: fragment("?->>'operation'", event.payload)
    )
  end

  describe "POST /groups/:id/projects" do
    test "the admin creates a project with optional fields", ctx do
      target_date = Calendar.today!() |> Date.to_iso8601()

      conn =
        post(ctx.admin_conn, projects_path(ctx), %{
          "name" => "  Sitio web ",
          "description" => "Rediseño",
          "target_date" => target_date
        })

      owner = ctx.owner
      group_id = ctx.group.id

      assert %{
               "data" => %{
                 "name" => "Sitio web",
                 "description" => "Rediseño",
                 "target_date" => ^target_date,
                 "group_id" => ^group_id,
                 "created_by" => ^owner,
                 "archived_at" => nil
               }
             } = json_response(conn, 201)
    end

    test "only the target date and description are optional", ctx do
      conn = post(ctx.admin_conn, projects_path(ctx), %{"name" => "Mínimo"})
      assert %{"data" => %{"description" => nil, "target_date" => nil}} = json_response(conn, 201)
    end

    test "rejects a new past target date on create and update", ctx do
      yesterday = Calendar.today!() |> Date.add(-1) |> Date.to_iso8601()

      conn =
        post(ctx.admin_conn, projects_path(ctx), %{"name" => "Pasado", "target_date" => yesterday})

      assert %{"errors" => %{"target_date" => ["must be today or later"]}} =
               json_response(conn, 422)

      project = project_fixture(ctx.group, ctx.owner)
      conn = patch(ctx.admin_conn, project_path(project), %{"target_date" => yesterday})

      assert %{"errors" => %{"target_date" => ["must be today or later"]}} =
               json_response(conn, 422)
    end

    test "invalid data is a validation error", ctx do
      for params <- [
            %{},
            %{"name" => "x"},
            %{"name" => String.duplicate("a", 101)},
            %{"name" => "Válido", "description" => String.duplicate("a", 501)},
            %{"name" => "Válido", "target_date" => "mañana"}
          ] do
        conn = post(ctx.admin_conn, projects_path(ctx), params)
        assert %{"type" => "/problems/validation-error"} = json_response(conn, 422)
      end
    end

    test "a repeated name is a conflict, but an archived name can be reused", ctx do
      first = project_fixture(ctx.group, ctx.owner, %{"name" => "Repetido"})

      conn = post(ctx.admin_conn, projects_path(ctx), %{"name" => "Repetido"})
      assert %{"type" => "/problems/conflict"} = json_response(conn, 409)

      assert json_response(post(ctx.admin_conn, archive_path(first), %{}), 200)

      conn = post(ctx.admin_conn, projects_path(ctx), %{"name" => "Repetido"})
      assert json_response(conn, 201)
    end

    test "the same name is allowed in another group", ctx do
      project_fixture(ctx.group, ctx.owner, %{"name" => "Compartido"})
      other_owner = user_id()
      other = group_fixture(other_owner, %{"name" => "Otro"})

      conn =
        post(authenticate(build_conn(), other_owner), ~p"/api/v1/groups/#{other.id}/projects", %{
          "name" => "Compartido"
        })

      assert json_response(conn, 201)
    end

    test "a member and a moderator are rejected; a stranger gets 404", ctx do
      for conn <- [ctx.member_conn, ctx.moderator_conn] do
        conn = post(conn, projects_path(ctx), %{"name" => "Nuevo"})
        assert %{"type" => "/problems/forbidden"} = json_response(conn, 403)
      end

      conn = post(ctx.stranger_conn, projects_path(ctx), %{"name" => "Nuevo"})
      assert %{"type" => "/problems/not-found"} = json_response(conn, 404)
    end

    test "an archived group rejects creation", ctx do
      Repo.update_all(from(g in Group, where: g.id == ^ctx.group.id),
        set: [archived_at: DateTime.utc_now()]
      )

      conn = post(ctx.admin_conn, projects_path(ctx), %{"name" => "Nuevo"})
      assert %{"type" => "/problems/group-archived"} = json_response(conn, 409)
    end
  end

  describe "GET" do
    test "members list active projects by name and see each one; strangers do not", ctx do
      b = project_fixture(ctx.group, ctx.owner, %{"name" => "Beta"})
      a = project_fixture(ctx.group, ctx.owner, %{"name" => "Alfa"})
      old = project_fixture(ctx.group, ctx.owner, %{"name" => "Viejo"})
      post(ctx.admin_conn, archive_path(old), %{})

      conn = get(ctx.member_conn, projects_path(ctx))
      assert %{"data" => [%{"id" => a_id}, %{"id" => b_id}]} = json_response(conn, 200)
      assert {a_id, b_id} == {a.id, b.id}

      conn = get(ctx.member_conn, projects_path(ctx) <> "?archived=true")
      old_id = old.id

      assert %{"data" => [%{"id" => ^old_id, "archived_at" => archived_at}]} =
               json_response(conn, 200)

      assert is_binary(archived_at)

      conn = get(ctx.member_conn, project_path(old))
      assert %{"data" => %{"id" => ^old_id}} = json_response(conn, 200)

      for conn <- [
            get(ctx.stranger_conn, projects_path(ctx)),
            get(ctx.stranger_conn, project_path(a))
          ] do
        assert %{"type" => "/problems/not-found"} = json_response(conn, 404)
      end
    end

    test "an unknown or malformed id is 404", ctx do
      conn = get(ctx.member_conn, ~p"/api/v1/projects/#{Ecto.UUID.generate()}")
      assert %{"type" => "/problems/not-found"} = json_response(conn, 404)

      conn = get(ctx.member_conn, "/api/v1/projects/no-es-uuid")
      assert %{"type" => "/problems/not-found"} = json_response(conn, 404)
    end

    test "a deleted group hides its projects", ctx do
      project = project_fixture(ctx.group, ctx.owner)

      Repo.update_all(from(g in Group, where: g.id == ^ctx.group.id),
        set: [deleted_at: DateTime.utc_now()]
      )

      conn = get(ctx.member_conn, project_path(project))
      assert %{"type" => "/problems/not-found"} = json_response(conn, 404)
    end
  end

  describe "PATCH /projects/:id" do
    test "the admin changes the data", ctx do
      project = project_fixture(ctx.group, ctx.owner)
      target_date = Calendar.today!() |> Date.add(1) |> Date.to_iso8601()

      conn =
        patch(ctx.admin_conn, project_path(project), %{
          "name" => "Renombrado",
          "description" => "Nueva",
          "target_date" => target_date
        })

      assert %{
               "data" => %{
                 "name" => "Renombrado",
                 "description" => "Nueva",
                 "target_date" => ^target_date
               }
             } = json_response(conn, 200)

      conn = patch(ctx.admin_conn, project_path(project), %{"target_date" => nil})

      assert %{"data" => %{"target_date" => nil, "name" => "Renombrado"}} =
               json_response(conn, 200)
    end

    test "invalid and repeated names are rejected", ctx do
      project = project_fixture(ctx.group, ctx.owner)
      project_fixture(ctx.group, ctx.owner, %{"name" => "Otro"})

      conn = patch(ctx.admin_conn, project_path(project), %{"name" => "x"})
      assert %{"type" => "/problems/validation-error"} = json_response(conn, 422)

      conn = patch(ctx.admin_conn, project_path(project), %{"name" => ""})
      assert %{"type" => "/problems/validation-error"} = json_response(conn, 422)

      conn = patch(ctx.admin_conn, project_path(project), %{"name" => "Otro"})
      assert %{"type" => "/problems/conflict"} = json_response(conn, 409)
    end

    test "non admins are rejected", ctx do
      project = project_fixture(ctx.group, ctx.owner)

      for conn <- [ctx.member_conn, ctx.moderator_conn] do
        conn = patch(conn, project_path(project), %{"name" => "Cambio"})
        assert %{"type" => "/problems/forbidden"} = json_response(conn, 403)
      end

      conn = patch(ctx.stranger_conn, project_path(project), %{"name" => "Cambio"})
      assert %{"type" => "/problems/not-found"} = json_response(conn, 404)
      assert Repo.get!(Project, project.id).name == "Sitio web"
    end

    test "an archived project is read only", ctx do
      project = project_fixture(ctx.group, ctx.owner)
      post(ctx.admin_conn, archive_path(project), %{})

      conn = patch(ctx.admin_conn, project_path(project), %{"name" => "Cambio"})
      assert %{"type" => "/problems/project-archived"} = json_response(conn, 409)
    end
  end

  describe "POST /projects/:id/finalize" do
    test "archives the project and keeps it readable", ctx do
      project = project_fixture(ctx.group, ctx.owner)

      conn = post(ctx.admin_conn, archive_path(project), %{})
      assert %{"data" => %{"archived_at" => archived_at}} = json_response(conn, 200)
      assert is_binary(archived_at)

      conn = get(ctx.member_conn, project_path(project))
      assert %{"data" => %{"archived_at" => ^archived_at}} = json_response(conn, 200)
    end

    test "archiving twice is 409", ctx do
      project = project_fixture(ctx.group, ctx.owner)
      post(ctx.admin_conn, archive_path(project), %{})

      conn = post(ctx.admin_conn, archive_path(project), %{})
      assert %{"type" => "/problems/project-archived"} = json_response(conn, 409)
    end

    test "non admins are rejected and the project stays active", ctx do
      project = project_fixture(ctx.group, ctx.owner)

      for conn <- [ctx.member_conn, ctx.moderator_conn] do
        conn = post(conn, archive_path(project), %{})
        assert %{"type" => "/problems/forbidden"} = json_response(conn, 403)
      end

      assert Repo.get!(Project, project.id).archived_at == nil
    end
  end
end
