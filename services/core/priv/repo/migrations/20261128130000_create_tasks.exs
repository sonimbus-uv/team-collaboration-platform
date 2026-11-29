defmodule Core.Repo.Migrations.CreateTasks do
  use Ecto.Migration

  def up do
    execute "CREATE TYPE task_status AS ENUM ('pending', 'in_progress', 'done')"

    create table(:tasks, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("gen_random_uuid()")
      add :project_id, references(:projects, type: :binary_id, on_delete: :nothing), null: false
      add :title, :text, null: false
      add :description, :text
      add :status, :task_status, null: false, default: "pending"
      add :assignee_id, :binary_id
      add :due_date, :date
      add :created_by, :binary_id, null: false
      add :version, :integer, null: false, default: 1
      add :status_changed_at, :timestamptz
      timestamps(type: :timestamptz, default: fragment("now()"))
    end

    create constraint(:tasks, :tasks_title_length, check: "char_length(title) BETWEEN 1 AND 200")

    create constraint(:tasks, :tasks_description_length,
             check: "description IS NULL OR char_length(description) <= 2000"
           )

    create constraint(:tasks, :tasks_version_positive, check: "version >= 1")

    create index(:tasks, [:project_id, :status])
    create index(:tasks, [:assignee_id])
  end

  def down do
    drop table(:tasks)
    execute "DROP TYPE task_status"
  end
end
