defmodule Core.Repo.Migrations.CreateProjects do
  use Ecto.Migration

  def change do
    create table(:projects, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("gen_random_uuid()")
      add :group_id, references(:groups, type: :binary_id, on_delete: :nothing), null: false
      add :name, :text, null: false
      add :description, :text
      add :target_date, :date
      add :created_by, :binary_id, null: false
      add :archived_at, :timestamptz
      timestamps(type: :timestamptz, default: fragment("now()"))
    end

    create constraint(:projects, :projects_name_length,
             check: "char_length(name) BETWEEN 2 AND 100"
           )

    create constraint(:projects, :projects_description_length,
             check: "description IS NULL OR char_length(description) <= 500"
           )

    create unique_index(:projects, [:group_id, :name],
             where: "archived_at IS NULL",
             name: :projects_group_id_name_active_index
           )

    create index(:projects, [:group_id])
  end
end
