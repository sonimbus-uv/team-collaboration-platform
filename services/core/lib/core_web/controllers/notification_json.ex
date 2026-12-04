defmodule CoreWeb.NotificationJSON do
  alias Core.Notifications.Notification

  def notification(%Notification{} = notification) do
    %{
      id: notification.id,
      type: notification.type,
      group_id: notification.group_id,
      payload: notification.payload,
      read_at: notification.read_at,
      created_at: notification.created_at
    }
  end
end
