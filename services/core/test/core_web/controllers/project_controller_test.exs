defmodule CoreWeb.ProjectControllerTest do
  use CoreWeb.ConnCase, async: true

  import Core.Fixtures
  import Ecto.Query

  alias Core.Community.Group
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
  defp archive_path(project), do: ~p"/api/v1/projects/#{project.id}/archive"

  describe "POST /groups/:id/projects" do
    test "the admin creates a project with optional fields", ctx do
      conn =
        post(ctx.admin_conn, projects_path(ctx), %{
          "name" => "  Sitio web ",
          "description" => "Rediseño",
          "target_date" => "2026-12-20"
        })

      owner = ctx.owner
      group_id = ctx.group.id

      assert %{
               "data" => %{
                 "name" => "Sitio web",
                 "description" => "Rediseño",
                 "target_date" => "2026-12-20",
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

      conn =
        patch(ctx.admin_conn, project_path(project), %{
          "name" => "Renombrado",
          "description" => "Nueva",
          "target_date" => "2027-01-15"
        })

      assert %{
               "data" => %{
                 "name" => "Renombrado",
                 "description" => "Nueva",
                 "target_date" => "2027-01-15"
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

  describe "POST /projects/:id/archive" do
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
