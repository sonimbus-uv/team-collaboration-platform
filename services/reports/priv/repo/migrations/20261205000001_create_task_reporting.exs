defmodule SonimbusReports.Repo.Migrations.CreateTaskReporting do
  use Ecto.Migration

  def change do
    create table(:task_report_baselines, primary_key: false) do
      add :group_id, :uuid, primary_key: true
      add :event_id, :uuid, null: false
      add :observed_at, :utc_datetime_usec, null: false
    end

    create table(:task_report_baseline_items, primary_key: false) do
      add :group_id, :uuid, primary_key: true
      add :task_id, :uuid, primary_key: true
      add :version, :bigint, null: false
      add :status, :text, null: false
    end

    create table(:task_report_events, primary_key: false) do
      add :event_id, :uuid, primary_key: true
      add :group_id, :uuid, null: false
      add :task_id, :uuid, null: false
      add :actor_id, :uuid, null: false
      add :version, :bigint, null: false
      add :operation, :text, null: false
      add :status, :text, null: false
      add :occurred_at, :utc_datetime_usec, null: false
    end

    create unique_index(:task_report_events, [:group_id, :task_id, :version])
    create index(:task_report_events, [:group_id, :occurred_at])
    create index(:message_events, [:group_id, :occurred_at])
  end
end
