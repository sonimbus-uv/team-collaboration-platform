defmodule Core.Events.ProcessedEvent do
  use Ecto.Schema

  @primary_key {:event_id, :binary_id, autogenerate: false}

  schema "processed_events" do
    field :type, :string
    field :processed_at, :utc_datetime_usec
  end
end
