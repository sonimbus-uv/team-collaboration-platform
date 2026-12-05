defmodule SonimbusReports.Release do
  @moduledoc "Runs migrations and records collection coverage from the release."

  alias SonimbusReports.{Messages, Repo}

  def migrate do
    Application.load(:sonimbus_reports)

    {:ok, _migrations, _apps} =
      Ecto.Migrator.with_repo(Repo, &Ecto.Migrator.run(&1, :up, all: true, prefix: "reports"))

    :ok
  end

  def start_collection!(timestamp) do
    Application.load(:sonimbus_reports)

    with {:ok, started_at, 0} <- DateTime.from_iso8601(timestamp),
         {:ok, :ok, _apps} <-
           Ecto.Migrator.with_repo(Repo, fn _repo ->
             Messages.start_collection(started_at)
           end) do
      :ok
    else
      {:ok, {:error, reason}, _apps} -> raise "Cannot start message collection: #{reason}"
      _ -> raise "Cannot start message collection. Check the UTC timestamp and database."
    end
  end
end
