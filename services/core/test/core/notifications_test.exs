defmodule Core.NotificationsTest do
  use CoreWeb.ChannelCase, async: true

  import Core.Fixtures
  import Core.AccessTokenHelpers
  import Ecto.Query

  alias Core.Community.Group
  alias Core.Notifications
  alias Core.Notifications.Notification
  alias Core.Repo
  alias CoreWeb.UserSocket

  describe "notify/4" do
    test "creates one unread notification per distinct recipient with references only" do
      a = user_id()
      b = user_id()
      group = group_fixture(a)

      assert {:ok, notifications} =
               Notifications.notify([a, b, a], :"task.assigned", group.id, %{
                 "task_id" => Ecto.UUID.generate()
               })

      assert length(notifications) == 2
      assert Enum.all?(notifications, &(&1.read_at == nil and &1.group_id == group.id))
      assert Enum.sort(Enum.map(notifications, & &1.recipient_id)) == Enum.sort([a, b])

      assert Repo.aggregate(from(n in Notification, where: n.recipient_id in ^[a, b]), :count) ==
               2
    end

    test "pushes notification.created to a connected recipient" do
      user = user_id()

      {:ok, socket} =
        connect(UserSocket, %{}, connect_info: %{auth_token: token_for(user)})

      {:ok, _, _socket} = subscribe_and_join(socket, "user:#{user}", %{})

      {:ok, [notification]} = Notifications.notify([user], :"role.changed", nil, %{})

      id = notification.id

      assert_push "notification.created", %{
        type: "notification.created",
        version: 1,
        payload: %{id: ^id, type: :"role.changed", read_at: nil}
      }
    end

    test "keeps the notification of a disconnected user (CU-31 FA-01)" do
      user = user_id()

      {:ok, [notification]} = Notifications.notify([user], :"role.changed", nil, %{})

      assert {:ok, %{notifications: [listed], unread_count: 1}} = Notifications.list(user, %{})
      assert listed.id == notification.id
    end

    test "rejects a type outside the catalogue" do
      assert_raise Ecto.ChangeError, fn ->
        Notifications.notify([user_id()], :desconocido, nil, %{})
      end
    end
  end

  describe "available?/2" do
    setup do
      owner = user_id()
      group = group_fixture(owner)
      channel = channel_fixture(group, owner)
      %{owner: owner, group: group, channel: channel}
    end

    test "is true while the user keeps access", ctx do
      member = user_id()
      member_fixture(ctx.group, member, :member)

      notification =
        notification_fixture(member, %{
          type: :"message.reply",
          group_id: ctx.group.id,
          payload: %{"channel_id" => ctx.channel.id}
        })

      assert Notifications.available?(notification, member)
    end

    test "is false when the user left, the group was deleted or the channel is gone", ctx do
      member = user_id()
      member_fixture(ctx.group, member, :member)

      with_channel =
        notification_fixture(member, %{
          type: :"message.reply",
          group_id: ctx.group.id,
          payload: %{"channel_id" => ctx.channel.id}
        })

      :ok = Core.Community.delete_channel(ctx.group.id, ctx.owner, ctx.channel.id)
      refute Notifications.available?(with_channel, member)

      plain = notification_fixture(member, %{type: :"role.changed", group_id: ctx.group.id})
      assert Notifications.available?(plain, member)

      Repo.update_all(from(g in Group, where: g.id == ^ctx.group.id),
        set: [deleted_at: DateTime.utc_now()]
      )

      refute Notifications.available?(plain, member)
    end

    test "is false for someone who is not a member", ctx do
      notification = notification_fixture(user_id(), %{group_id: ctx.group.id})
      refute Notifications.available?(notification, notification.recipient_id)
    end

    test "is true without a related group" do
      user = user_id()
      assert Notifications.available?(notification_fixture(user), user)
    end
  end
end
