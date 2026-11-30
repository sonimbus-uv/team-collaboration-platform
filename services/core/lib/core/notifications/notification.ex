defmodule Core.Notifications.Notification do
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @types [
    :"message.reply",
    :"task.assigned",
    :"role.changed",
    :"moderation.applied",
    :"voice.activity"
  ]

  schema "notifications" do
    field :recipient_id, :binary_id
    field :group_id, :binary_id
    field :type, Ecto.Enum, values: @types
    field :payload, :map, default: %{}
    field :read_at, :utc_datetime_usec
    field :created_at, :utc_datetime_usec
  end

  def types, do: @types
end
