defmodule Core.Repo.Migrations.CreateOutboxEvents do
  use Ecto.Migration

  def change do
    create table(:outbox_events, primary_key: false) do
      add :event_id, :binary_id, primary_key: true, default: fragment("gen_random_uuid()")
      add :type, :text, null: false
      add :version, :integer, null: false, default: 1
      add :correlation_id, :binary_id
      add :occurred_at, :timestamptz, null: false, default: fragment("now()")
      add :payload, :map, null: false
      add :published_at, :timestamptz
    end

    create index(:outbox_events, [:occurred_at],
             where: "published_at IS NULL",
             name: :outbox_events_pending_index
           )

    create table(:processed_events, primary_key: false) do
      add :event_id, :binary_id, primary_key: true
      add :type, :text, null: false
      add :processed_at, :timestamptz, null: false, default: fragment("now()")
    end

    create index(:processed_events, [:processed_at])
  end
end
