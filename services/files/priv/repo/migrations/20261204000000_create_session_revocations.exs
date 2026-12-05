defmodule SonimbusFiles.Repo.Migrations.CreateSessionRevocations do
  use Ecto.Migration

  def change do
    create table(:session_revocations, prefix: "files", primary_key: false) do
      add :session_id, :binary_id, primary_key: true
      add :expires_at, :utc_datetime_usec, null: false
    end

    create index(:session_revocations, [:expires_at], prefix: "files")
  end
end
