defmodule Mix.Tasks.Reports.StartCollection do
  @moduledoc "Records the guaranteed start of message collection."

  use Mix.Task

  @shortdoc "Records the guaranteed start of message collection"

  @impl true
  def run([timestamp]) do
    case DateTime.from_iso8601(timestamp) do
      {:ok, started_at, 0} ->
        Mix.Task.run("app.start")
        record(started_at)

      _ ->
        Mix.raise("Expected an ISO 8601 timestamp in UTC.")
    end
  end

  def run(_args), do: Mix.raise("Usage: mix reports.start_collection UTC_TIMESTAMP")

  defp record(started_at) do
    case SonimbusReports.Messages.start_collection(started_at) do
      :ok -> Mix.shell().info("Message collection start recorded.")
      {:error, :already_started} -> Mix.raise("Message collection start is already recorded.")
      {:error, :future_start} -> Mix.raise("Message collection cannot start in the future.")
      {:error, :storage_unavailable} -> Mix.raise("Reports database unavailable.")
    end
  end
end
