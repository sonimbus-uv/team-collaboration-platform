defmodule Core.Repo.Migrations.CreateTaskReportingStreams do
  use Ecto.Migration

  def change do
    create table(:task_reporting_streams, primary_key: false) do
      add :group_id, references(:groups, type: :binary_id, on_delete: :delete_all),
        primary_key: true

      add :last_event_at, :timestamptz, null: false
    end

    create index(:outbox_events, [:occurred_at, :event_id],
             where:
               "published_at IS NULL AND type IN ('task.reporting_baseline', 'task.reporting_updated')",
             name: :outbox_events_pending_task_reporting_index
           )
  end
end
