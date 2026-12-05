defmodule CoreWeb.ReportsAccessTest do
  use Core.DataCase, async: false

  alias Core.Community
  alias Core.Community.Member
  alias CoreWeb.ReportsAccess

  @path "/internal/v1/groups/check-access"
  @token "reports-core-test-credential"

  setup do
    previous = Application.fetch_env(:core, ReportsAccess)
    Application.put_env(:core, ReportsAccess, credential_digest: :crypto.hash(:sha256, @token))

    on_exit(fn ->
      case previous do
        :error -> Application.delete_env(:core, ReportsAccess)
        {:ok, config} -> Application.put_env(:core, ReportsAccess, config)
      end
    end)

    admin = Ecto.UUID.generate()
    {:ok, group} = Community.create_group(admin, %{"name" => "Reportes de equipo"})
    %{admin: admin, group_id: group.id}
  end

  test "requires a service credential and denies users outside the group", ctx do
    assert %{status: 401} = request(ctx.admin, ctx.group_id, "wrong-credential")

    assert %{status: 200, resp_body: ~s({"allowed":false})} =
             request(Ecto.UUID.generate(), ctx.group_id)
  end

  test "reads the current role for every request", ctx do
    assert %{status: 200, resp_body: ~s({"allowed":true})} = request(ctx.admin, ctx.group_id)

    Repo.get_by!(Member, group_id: ctx.group_id, user_id: ctx.admin)
    |> Ecto.Changeset.change(role: :member)
    |> Repo.update!()

    assert %{status: 200, resp_body: ~s({"allowed":false})} = request(ctx.admin, ctx.group_id)
  end

  defp request(user_id, group_id, token \\ @token) do
    body = Jason.encode!(%{user_id: user_id, group_id: group_id, action: "view_reports"})

    Plug.Test.conn(:post, @path, body)
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    |> ReportsAccess.call(ReportsAccess.init([]))
  end
end
