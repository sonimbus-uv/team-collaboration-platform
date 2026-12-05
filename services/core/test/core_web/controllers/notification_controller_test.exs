defmodule CoreWeb.NotificationControllerTest do
  use CoreWeb.ConnCase, async: true

  import Core.Fixtures
  import Ecto.Query

  alias Core.Notifications.Notification
  alias Core.Repo

  @path "/api/v1/me/notifications"

  setup %{conn: conn} do
    user = user_id()

    %{
      user: user,
      conn: authenticate(conn, user),
      other_conn: authenticate(build_conn(), user_id())
    }
  end

  defp seed(user, count) do
    base = DateTime.utc_now() |> DateTime.add(-3_600, :second)

    for i <- 1..count do
      notification_fixture(user, %{created_at: DateTime.add(base, i, :second)})
    end
  end

  describe "GET /me/notifications" do
    test "requires authentication" do
      conn = get(build_conn(), @path)
      assert %{"type" => "/problems/unauthorized"} = json_response(conn, 401)
    end

    test "lists the newest first with the unread counter", ctx do
      [first, second, third] = seed(ctx.user, 3)

      Repo.update_all(from(n in Notification, where: n.id == ^second.id),
        set: [read_at: DateTime.utc_now()]
      )

      notification_fixture(user_id())

      conn = get(ctx.conn, @path)

      assert %{"data" => data, "next_cursor" => nil, "unread_count" => 2} =
               json_response(conn, 200)

      assert Enum.map(data, & &1["id"]) == [third.id, second.id, first.id]
      assert [%{"type" => "role.changed", "read_at" => nil, "payload" => %{}}, _, _] = data
    end

    test "pages by cursor without repeating or skipping", ctx do
      ids = ctx.user |> seed(5) |> Enum.map(& &1.id) |> Enum.reverse()

      conn = get(ctx.conn, @path <> "?limit=2")
      assert %{"data" => page1, "next_cursor" => cursor1} = json_response(conn, 200)
      assert is_binary(cursor1)

      conn = get(ctx.conn, @path <> "?limit=2&before=#{cursor1}")
      assert %{"data" => page2, "next_cursor" => cursor2} = json_response(conn, 200)

      conn = get(ctx.conn, @path <> "?limit=2&before=#{cursor2}")
      assert %{"data" => page3, "next_cursor" => nil} = json_response(conn, 200)

      assert Enum.map(page1 ++ page2 ++ page3, & &1["id"]) == ids
      assert length(page3) == 1
    end

    test "the unread filter hides read ones but the counter is global", ctx do
      [old, _new] = seed(ctx.user, 2)

      Repo.update_all(from(n in Notification, where: n.id == ^old.id),
        set: [read_at: DateTime.utc_now()]
      )

      conn = get(ctx.conn, @path <> "?unread=true")
      assert %{"data" => [%{"read_at" => nil}], "unread_count" => 1} = json_response(conn, 200)
    end

    test "never shows another user's notifications", ctx do
      seed(ctx.user, 2)

      conn = get(ctx.other_conn, @path)
      assert %{"data" => [], "unread_count" => 0} = json_response(conn, 200)
    end

    test "an invalid limit or cursor is a validation error", ctx do
      [mine] = seed(ctx.user, 1)
      foreign = notification_fixture(user_id())

      for query <- [
            "limit=0",
            "limit=101",
            "limit=abc",
            "before=no-es-uuid",
            "before=#{Ecto.UUID.generate()}",
            "before=#{foreign.id}"
          ] do
        conn = get(ctx.conn, @path <> "?" <> query)
        assert %{"type" => "/problems/validation-error"} = json_response(conn, 422)
      end

      assert json_response(get(ctx.conn, @path <> "?limit=100&before=#{mine.id}"), 200)
    end
  end

  describe "POST /me/notifications/:id/read" do
    test "marks it read once and keeps the first date", ctx do
      [notification] = seed(ctx.user, 1)

      conn = post(ctx.conn, "#{@path}/#{notification.id}/read")
      assert %{"data" => %{"read_at" => first}, "available" => true} = json_response(conn, 200)
      assert is_binary(first)

      conn = post(ctx.conn, "#{@path}/#{notification.id}/read")
      assert %{"data" => %{"read_at" => ^first}} = json_response(conn, 200)

      conn = get(ctx.conn, @path)
      assert %{"unread_count" => 0, "data" => [%{"read_at" => ^first}]} = json_response(conn, 200)
    end

    test "another user cannot read it and it stays unread", ctx do
      [notification] = seed(ctx.user, 1)

      conn = post(ctx.other_conn, "#{@path}/#{notification.id}/read")
      assert %{"type" => "/problems/not-found"} = json_response(conn, 404)
      assert Repo.get!(Notification, notification.id).read_at == nil
    end

    test "an unknown or malformed id is 404", ctx do
      for id <- [Ecto.UUID.generate(), "no-es-uuid"] do
        conn = post(ctx.conn, "#{@path}/#{id}/read")
        assert %{"type" => "/problems/not-found"} = json_response(conn, 404)
      end
    end

    test "a notification of a gone group is marked read and reported unavailable", ctx do
      owner = user_id()
      group = group_fixture(owner)
      member_fixture(group, ctx.user, :member)
      notification = notification_fixture(ctx.user, %{type: :"role.changed", group_id: group.id})

      Repo.update_all(from(g in Core.Community.Group, where: g.id == ^group.id),
        set: [deleted_at: DateTime.utc_now()]
      )

      conn = post(ctx.conn, "#{@path}/#{notification.id}/read")
      assert %{"data" => %{"read_at" => read_at}, "available" => false} = json_response(conn, 200)
      assert is_binary(read_at)
    end
  end

  describe "POST /me/notifications/read-all" do
    test "marks only the caller's unread ones and reports how many", ctx do
      [first | _] = seed(ctx.user, 3)

      Repo.update_all(from(n in Notification, where: n.id == ^first.id),
        set: [read_at: DateTime.utc_now()]
      )

      stranger = notification_fixture(user_id())

      conn = post(ctx.conn, "#{@path}/read-all")
      assert %{"data" => %{"updated" => 2}} = json_response(conn, 200)

      assert %{"unread_count" => 0} = json_response(get(ctx.conn, @path), 200)
      assert Repo.get!(Notification, stranger.id).read_at == nil

      conn = post(ctx.conn, "#{@path}/read-all")
      assert %{"data" => %{"updated" => 0}} = json_response(conn, 200)
    end
  end
end
