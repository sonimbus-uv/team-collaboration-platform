defmodule Core.Notifications do
  import Ecto.Query

  alias Core.Community
  alias Core.Notifications.Notification
  alias Core.{Realtime, Repo}

  @default_limit 50
  @max_limit 100

  def notify(recipient_ids, type, group_id, payload) do
    notifications = insert_notifications(recipient_ids, type, group_id, payload)
    broadcast_notifications(notifications)
    {:ok, notifications}
  end

  def insert_notifications(recipient_ids, type, group_id, payload) do
    now = DateTime.utc_now()

    rows =
      for recipient_id <- Enum.uniq(recipient_ids) do
        %{
          id: Ecto.UUID.generate(),
          recipient_id: recipient_id,
          group_id: group_id,
          type: type,
          payload: payload,
          created_at: now
        }
      end

    {_count, notifications} = Repo.insert_all(Notification, rows, returning: true)

    notifications
  end

  def broadcast_notifications(notifications) do
    for notification <- notifications do
      Realtime.broadcast_to_user(
        notification.recipient_id,
        "notification.created",
        CoreWeb.NotificationJSON.notification(notification)
      )
    end
  end

  def list(user_id, params) do
    with {:ok, limit} <- cast_limit(params["limit"]),
         {:ok, cursor} <- cast_cursor(user_id, params["before"]) do
      base = from n in Notification, where: n.recipient_id == ^user_id

      query =
        base
        |> filter_unread(params["unread"])
        |> after_cursor(cursor)
        |> order_by([n], desc: n.created_at, desc: n.id)
        |> limit(^(limit + 1))

      {page, rest} = query |> Repo.all() |> Enum.split(limit)
      next_cursor = if rest == [], do: nil, else: List.last(page).id

      unread_count =
        Repo.aggregate(from(n in base, where: is_nil(n.read_at)), :count)

      {:ok, %{notifications: page, next_cursor: next_cursor, unread_count: unread_count}}
    end
  end

  def mark_read(user_id, notification_id) do
    with {:ok, id} <- cast_uuid(notification_id) do
      Repo.update_all(
        from(n in Notification,
          where: n.id == ^id and n.recipient_id == ^user_id and is_nil(n.read_at)
        ),
        set: [read_at: DateTime.utc_now()]
      )

      case Repo.get_by(Notification, id: id, recipient_id: user_id) do
        nil -> {:error, :not_found}
        notification -> {:ok, notification, available?(notification, user_id)}
      end
    end
  end

  def mark_all_read(user_id) do
    {count, _} =
      Repo.update_all(
        from(n in Notification, where: n.recipient_id == ^user_id and is_nil(n.read_at)),
        set: [read_at: DateTime.utc_now()]
      )

    {:ok, count}
  end

  def available?(%Notification{group_id: nil}, _user_id), do: true

  def available?(%Notification{group_id: group_id, payload: payload}, user_id) do
    match?({:ok, _group, _role}, Community.get_group_for_member(group_id, user_id)) and
      channel_available?(payload["channel_id"], user_id)
  end

  defp channel_available?(nil, _user_id), do: true

  defp channel_available?(channel_id, user_id),
    do: match?({:ok, _, _, _}, Community.get_channel_for_member(channel_id, user_id))

  defp filter_unread(query, unread) when unread in ["true", true],
    do: from(n in query, where: is_nil(n.read_at))

  defp filter_unread(query, _unread), do: query

  defp after_cursor(query, nil), do: query

  defp after_cursor(query, %Notification{id: id, created_at: created_at}) do
    from n in query,
      where: n.created_at < ^created_at or (n.created_at == ^created_at and n.id < ^id)
  end

  defp cast_limit(nil), do: {:ok, @default_limit}

  defp cast_limit(value) do
    case parse_integer(value) do
      {:ok, limit} when limit >= 1 and limit <= @max_limit -> {:ok, limit}
      _ -> {:error, field_error(:limit, "must be between 1 and #{@max_limit}")}
    end
  end

  defp parse_integer(value) when is_integer(value), do: {:ok, value}

  defp parse_integer(value) when is_binary(value) do
    case Integer.parse(value) do
      {integer, ""} -> {:ok, integer}
      _ -> :error
    end
  end

  defp parse_integer(_value), do: :error

  defp cast_cursor(_user_id, nil), do: {:ok, nil}

  defp cast_cursor(user_id, before) do
    with {:ok, id} <- cast_uuid(before),
         %Notification{} = notification <-
           Repo.get_by(Notification, id: id, recipient_id: user_id) do
      {:ok, notification}
    else
      _ -> {:error, field_error(:before, "is not a valid cursor")}
    end
  end

  defp cast_uuid(value) do
    case Ecto.UUID.cast(value) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, :not_found}
    end
  end

  defp field_error(field, message) do
    Ecto.Changeset.add_error(Ecto.Changeset.change({%{}, %{field => :string}}), field, message)
  end
end
