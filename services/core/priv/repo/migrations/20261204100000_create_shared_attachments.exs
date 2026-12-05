defmodule Core.Repo.Migrations.CreateSharedAttachments do
  use Ecto.Migration

  def change do
    create table(:shared_attachments, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :file_id, :binary_id, null: false
      add :message_id, :binary_id, null: false
      add :group_id, :binary_id, null: false
      add :channel_id, :binary_id, null: false
      add :author_id, :binary_id, null: false
      add :filename, :string, null: false
      add :media_type, :string, null: false
      add :size_bytes, :integer, null: false
      add :shared_at, :utc_datetime_usec, null: false
    end

    create unique_index(:shared_attachments, [:message_id, :file_id])
    create index(:shared_attachments, [:group_id, :shared_at, :id])
  end
end
