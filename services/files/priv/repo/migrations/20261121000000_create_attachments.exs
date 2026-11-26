defmodule SonimbusFiles.Repo.Migrations.CreateAttachments do
  use Ecto.Migration

  def change do
    create table(:attachments, prefix: "files", primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :channel_id, :binary_id, null: false
      add :uploader_id, :binary_id, null: false
      add :original_name, :string, null: false
      add :media_type, :string, null: false
      add :size_bytes, :bigint, null: false
      add :object_key, :string, null: false
      add :status, :string, null: false, default: "pending"

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:attachments, [:object_key], prefix: "files")
    create index(:attachments, [:channel_id, :inserted_at], prefix: "files")

    create constraint(:attachments, :attachments_positive_size,
             prefix: "files",
             check: "size_bytes > 0"
           )

    create constraint(:attachments, :attachments_valid_status,
             prefix: "files",
             check: "status IN ('pending', 'ready')"
           )
  end
end
