defmodule Core.Repo.Migrations.CreateNotifications do
  use Ecto.Migration

  def change do
    create table(:notifications, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("gen_random_uuid()")
      add :recipient_id, :binary_id, null: false
      add :group_id, references(:groups, type: :binary_id, on_delete: :nothing)
      add :type, :text, null: false
      add :payload, :map, null: false, default: fragment("'{}'::jsonb")
      add :read_at, :timestamptz
      add :created_at, :timestamptz, null: false, default: fragment("now()")
    end

    create index(:notifications, [:recipient_id, "created_at DESC"])

    create index(:notifications, [:recipient_id],
             where: "read_at IS NULL",
             name: :notifications_recipient_id_unread_index
           )
  end
end
