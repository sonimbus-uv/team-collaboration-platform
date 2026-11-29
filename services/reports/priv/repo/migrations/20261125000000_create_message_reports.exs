defmodule SonimbusReports.Repo.Migrations.CreateMessageReports do
  use Ecto.Migration

  def change do
    create table(:message_collection, primary_key: false) do
      add :id, :integer, primary_key: true
      add :started_at, :utc_datetime_usec, null: false
      add :time_zone, :text, null: false
    end

    create constraint(:message_collection, :single_collection, check: "id = 1")

    create table(:message_events, primary_key: false) do
      add :event_id, :uuid, primary_key: true
      add :message_id, :uuid, null: false
      add :group_id, :uuid, null: false
      add :occurred_at, :utc_datetime_usec, null: false
    end

    create table(:daily_messages, primary_key: false) do
      add :group_id, :uuid, primary_key: true
      add :day, :date, primary_key: true
      add :count, :bigint, null: false
    end
  end
end
