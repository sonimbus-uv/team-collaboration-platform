defmodule Core.Projects.Task do
  use Ecto.Schema
  import Ecto.Changeset

  alias Core.Projects.Calendar

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @timestamps_opts [type: :utc_datetime_usec]
  @statuses [:pending, :in_progress, :done]

  schema "tasks" do
    belongs_to :project, Core.Projects.Project
    field :title, :string
    field :description, :string
    field :status, Ecto.Enum, values: @statuses, default: :pending
    field :assignee_id, :binary_id
    field :due_date, :date
    field :created_by, :binary_id
    field :version, :integer, default: 1
    field :status_changed_at, :utc_datetime_usec

    timestamps()
  end

  def statuses, do: @statuses

  def create_changeset(task, attrs, created_by) do
    task
    |> cast(attrs, [:title, :description, :due_date])
    |> update_change(:title, &trim/1)
    |> validate_required([:title])
    |> validate_fields()
    |> put_change(:created_by, created_by)
  end

  def update_changeset(task, attrs) do
    task
    |> cast(attrs, [:title, :description, :due_date])
    |> update_change(:title, &trim/1)
    |> validate_required([:title])
    |> validate_fields()
  end

  defp validate_fields(changeset) do
    changeset
    |> validate_length(:title, min: 1, max: 200)
    |> validate_length(:description, max: 2000)
    |> Calendar.validate_date(:due_date)
    |> check_constraint(:title, name: :tasks_title_length)
    |> check_constraint(:description, name: :tasks_description_length)
  end

  defp trim(value) when is_binary(value), do: String.trim(value)
  defp trim(value), do: value
end
