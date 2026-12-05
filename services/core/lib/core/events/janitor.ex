defmodule Core.Events.Janitor do
  use GenServer

  @interval_ms 3_600_000

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(_opts) do
    schedule()
    {:ok, %{}}
  end

  @impl true
  def handle_info(:purge, state) do
    Core.Events.purge_processed()
    schedule()
    {:noreply, state}
  end

  defp schedule, do: Process.send_after(self(), :purge, @interval_ms)
end
