defmodule CoreWeb.NotificationController do
  use CoreWeb, :controller

  alias Core.Notifications
  alias CoreWeb.NotificationJSON

  action_fallback CoreWeb.FallbackController

  def index(conn, params) do
    with {:ok, page} <-
           Notifications.list(
             conn.assigns.current_user_id,
             Map.take(params, ["before", "limit", "unread"])
           ) do
      json(conn, %{
        data: Enum.map(page.notifications, &NotificationJSON.notification/1),
        next_cursor: page.next_cursor,
        unread_count: page.unread_count
      })
    end
  end

  def read(conn, %{"id" => id}) do
    with {:ok, notification, available} <-
           Notifications.mark_read(conn.assigns.current_user_id, id) do
      json(conn, %{data: NotificationJSON.notification(notification), available: available})
    end
  end

  def read_all(conn, _params) do
    {:ok, count} = Notifications.mark_all_read(conn.assigns.current_user_id)
    json(conn, %{data: %{updated: count}})
  end
end
