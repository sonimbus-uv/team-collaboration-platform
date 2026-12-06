defmodule SonimbusFiles.Repo.Migrations.IndexPendingAttachments do
  use Ecto.Migration

  def change do
    create index(:attachments, [:inserted_at, :id], prefix: "files", where: "status = 'pending'")
  end
end
