defmodule Core.TaskReporting.Stream do
  use Ecto.Schema

  @primary_key {:group_id, :binary_id, autogenerate: false}
  schema "task_reporting_streams" do
    field :last_event_at, :utc_datetime_usec
  end
end
