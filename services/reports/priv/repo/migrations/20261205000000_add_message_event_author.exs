defmodule SonimbusReports.Repo.Migrations.AddMessageEventAuthor do
  use Ecto.Migration

  def change do
    alter table(:message_events) do
      add :author_id, :uuid
    end
  end
end
