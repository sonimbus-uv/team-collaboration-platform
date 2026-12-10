defmodule SonimbusReports.Repo.Migrations.CreateExportSnapshots do
  use Ecto.Migration

  def change do
    create table(:export_snapshots, primary_key: false) do
      add :id, :uuid, primary_key: true
      add :group_id, :uuid, null: false
      add :kind, :text, null: false
      add :report, :map, null: false
      add :expires_at, :utc_datetime_usec, null: false
    end

    create index(:export_snapshots, [:expires_at])
  end
end
