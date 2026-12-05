defmodule CoreWeb.ChannelAccessRouterTest do
  use Core.DataCase, async: false

  import Core.Fixtures
  import Plug.Conn
  import Plug.Test

  alias CoreWeb.ChannelAccessRouter

  @gateway {172, 30, 252, 2}
  @token "svc_" <> :binary.copy("A", 43)

  setup do
    Application.put_env(:core, ChannelAccessRouter, %{
      gateway_ip: @gateway,
      token_digest: :crypto.hash(:sha256, @token)
    })

    on_exit(fn -> Application.delete_env(:core, ChannelAccessRouter) end)
    admin = user_id()
    group = group_fixture(admin)
    %{admin: admin, group: group, channel: channel_fixture(group, admin)}
  end

  test "accepts the Files credential only through the gateway", context do
    assert request(context.channel, context.admin, "read", @token, {127, 0, 0, 1}).status == 404
    assert request(context.channel, context.admin, "read", "wrong").status == 401
    assert request(context.channel, context.admin, "read").status == 200
  end

  test "denies access by membership, role, channel type and write status", context do
    %{group: group, admin: admin, channel: channel} = context
    member = user_id()
    member_fixture(group, member, :member)
    restricted = channel_fixture(group, admin, %{"name" => "equipo", "min_role" => "moderator"})
    voice = channel_fixture(group, admin, %{"name" => "voz", "type" => "voice"})

    assert allowed?(request(channel, member, "write"))
    refute allowed?(request(channel, user_id(), "read"))
    refute allowed?(request(restricted, member, "read"))
    refute allowed?(request(voice, admin, "write"))

    assert {:ok, _, _} = Core.Community.archive_group(group.id, admin)
    assert allowed?(request(channel, member, "read"))
    refute allowed?(request(channel, member, "write"))
  end

  test "rejects invalid query parameters", context do
    assert request(context.channel, "invalid", "read").status == 422
    assert request(context.channel, context.admin, "delete").status == 422
  end

  defp request(channel, user, action, token \\ @token, address \\ @gateway) do
    :get
    |> conn("/internal/v1/channels/#{channel.id}/access?user_id=#{user}&action=#{action}")
    |> put_peer_data(%{address: address, port: 12345, ssl_cert: nil})
    |> put_req_header("authorization", "Bearer " <> token)
    |> ChannelAccessRouter.call(ChannelAccessRouter.init([]))
  end

  defp allowed?(%{status: 200, resp_body: body}), do: Jason.decode!(body)["data"]["allowed"]
end
