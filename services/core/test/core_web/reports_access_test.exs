defmodule CoreWeb.ReportsAccessTest do
  use Core.DataCase, async: false

  alias Core.Community
  alias Core.Community.Member
  alias CoreWeb.ReportsAccess

  @path "/internal/v1/groups/check-access"
  @token "svc_" <> :binary.copy("A", 43)
  @gateway {172, 30, 254, 2}

  setup do
    previous = Application.fetch_env(:core, ReportsAccess)

    Application.put_env(:core, ReportsAccess,
      credential_digest: :crypto.hash(:sha256, @token),
      gateway_ip: @gateway
    )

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

  test "requires the private gateway and ignores forwarded source addresses", ctx do
    assert %{status: 404} = request(ctx.admin, ctx.group_id, @token, {127, 0, 0, 1})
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

  test "returns only requested display names for an authorized report", ctx do
    historical_member = Ecto.UUID.generate()
    missing = Ecto.UUID.generate()

    Repo.insert!(%Core.Profiles.UserProfile{
      user_id: historical_member,
      display_name: "Ana López",
      updated_at: DateTime.utc_now()
    })

    params = %{
      user_id: ctx.admin,
      group_id: ctx.group_id,
      action: "report_member_names",
      member_ids: [historical_member, missing]
    }

    assert %{status: 200, resp_body: body} = send_request(params, @token, @gateway)

    assert %{
             "allowed" => true,
             "member_names" => %{^historical_member => "Ana López", ^missing => nil}
           } =
             Jason.decode!(body)

    denied = %{params | user_id: Ecto.UUID.generate()}

    assert %{status: 200, resp_body: ~s({"allowed":false})} =
             send_request(denied, @token, @gateway)
  end

  defp request(user_id, group_id, token \\ @token, peer_ip \\ @gateway) do
    send_request(%{user_id: user_id, group_id: group_id, action: "view_reports"}, token, peer_ip)
  end

  defp send_request(params, token, peer_ip) do
    Plug.Test.conn(:post, @path, Jason.encode!(params))
    |> Plug.Test.put_peer_data(%{address: peer_ip, port: 12345, ssl_cert: nil})
    |> Plug.Conn.put_req_header("x-forwarded-for", "172.30.254.2")
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    |> ReportsAccess.call(ReportsAccess.init([]))
  end
end
