defmodule Core.Repo.Migrations.AddProjectTrash do
  use Ecto.Migration

  def change do
    alter table(:projects) do
      add :deleted_at, :timestamptz
    end

    drop index(:projects, [:group_id, :name],
           where: "archived_at IS NULL",
           name: :projects_group_id_name_active_index
         )

    create unique_index(:projects, [:group_id, :name],
             where: "archived_at IS NULL AND deleted_at IS NULL",
             name: :projects_group_id_name_active_index
           )

    create index(:projects, [:target_date],
             where: "archived_at IS NULL AND deleted_at IS NULL AND target_date IS NOT NULL"
           )
  end
end
