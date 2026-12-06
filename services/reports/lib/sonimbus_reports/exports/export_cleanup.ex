defmodule SonimbusReports.ExportCleanup do
  @moduledoc false

  use GenServer

  @interval :timer.minutes(5)

  def start_link(_options), do: GenServer.start_link(__MODULE__, nil)

  @impl true
  def init(nil) do
    schedule()
    {:ok, nil}
  end

  @impl true
  def handle_info(:purge, nil) do
    SonimbusReports.ExportSnapshot.purge_expired()
    schedule()
    {:noreply, nil}
  end

  defp schedule, do: Process.send_after(self(), :purge, @interval)
end
