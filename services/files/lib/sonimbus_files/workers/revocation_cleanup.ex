defmodule SonimbusFiles.Workers.RevocationCleanup do
  @moduledoc false

  use GenServer

  alias SonimbusFiles.Failure
  alias SonimbusFiles.Persistence.SessionRevocations

  @interval_ms :timer.hours(1)
  @retention_seconds 3_600

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @impl true
  def init(state) do
    schedule_cleanup()
    {:ok, state}
  end

  @impl true
  def handle_info(:cleanup, state) do
    cutoff = DateTime.add(DateTime.utc_now(), -@retention_seconds, :second)

    case SessionRevocations.purge_before(cutoff) do
      {:ok, _deleted_count} -> :ok
      {:error, failure} -> Failure.log(failure)
    end

    schedule_cleanup()
    {:noreply, state}
  end

  defp schedule_cleanup, do: Process.send_after(self(), :cleanup, @interval_ms)
end
