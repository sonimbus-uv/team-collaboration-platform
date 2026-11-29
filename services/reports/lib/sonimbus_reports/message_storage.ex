defmodule SonimbusReports.MessageStorage.Collection do
  use Ecto.Schema

  @schema_prefix "reports"
  @primary_key {:id, :integer, []}
  schema "message_collection" do
    field(:started_at, :utc_datetime_usec)
    field(:time_zone, :string)
  end
end

defmodule SonimbusReports.MessageStorage.Event do
  use Ecto.Schema

  @schema_prefix "reports"
  @primary_key {:event_id, Ecto.UUID, []}
  schema "message_events" do
    field(:message_id, Ecto.UUID)
    field(:group_id, Ecto.UUID)
    field(:occurred_at, :utc_datetime_usec)
  end
end

defmodule SonimbusReports.MessageStorage.DailyCount do
  use Ecto.Schema

  @schema_prefix "reports"
  @primary_key false
  schema "daily_messages" do
    field(:group_id, Ecto.UUID, primary_key: true)
    field(:day, :date, primary_key: true)
    field(:count, :integer)
  end
end
