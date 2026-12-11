defmodule Core.Projects.Project do
  use Ecto.Schema
  import Ecto.Changeset

  alias Core.Projects.Calendar

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @timestamps_opts [type: :utc_datetime_usec]

  schema "projects" do
    belongs_to :group, Core.Community.Group
    field :name, :string
    field :description, :string
    field :target_date, :date
    field :created_by, :binary_id
    field :archived_at, :utc_datetime_usec
    field :deleted_at, :utc_datetime_usec

    timestamps()
  end

  def create_changeset(project, attrs, created_by) do
    project
    |> cast(attrs, [:name, :description, :target_date])
    |> update_change(:name, &trim/1)
    |> validate_required([:name])
    |> validate_fields()
    |> put_change(:created_by, created_by)
  end

  def update_changeset(project, attrs) do
    project
    |> cast(attrs, [:name, :description, :target_date])
    |> update_change(:name, &trim/1)
    |> validate_required([:name])
    |> validate_fields()
  end

  defp validate_fields(changeset) do
    changeset
    |> validate_length(:name, min: 2, max: 100)
    |> validate_length(:description, max: 500)
    |> Calendar.validate_date(:target_date)
    |> check_constraint(:name, name: :projects_name_length)
    |> check_constraint(:description, name: :projects_description_length)
    |> unique_constraint(:name,
      name: :projects_group_id_name_active_index,
      message: "has already been taken"
    )
  end

  defp trim(value) when is_binary(value), do: String.trim(value)
  defp trim(value), do: value
end
