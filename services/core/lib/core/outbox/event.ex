defmodule Core.Outbox.Event do
  use Ecto.Schema

  @primary_key {:event_id, :binary_id, autogenerate: true}

  schema "outbox_events" do
    field :type, :string
    field :version, :integer, default: 1
    field :correlation_id, :binary_id
    field :occurred_at, :utc_datetime_usec, autogenerate: {DateTime, :utc_now, []}
    field :payload, :map
    field :published_at, :utc_datetime_usec
  end
end
