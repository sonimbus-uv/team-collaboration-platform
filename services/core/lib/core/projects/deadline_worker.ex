defmodule Core.Projects.DeadlineWorker do
  use GenServer
  require Logger

  alias Core.Projects
  alias Core.Projects.Calendar

  @interval :timer.minutes(1)
  @batch_size 100

  def start_link(options), do: GenServer.start_link(__MODULE__, options)

  @impl true
  def init(options) do
    send(self(), :finalize_due)
    {:ok, Keyword.fetch!(options, :time_zone)}
  end

  @impl true
  def handle_info(:finalize_due, time_zone) do
    finalize_due(time_zone)
    Process.send_after(self(), :finalize_due, @interval)
    {:noreply, time_zone}
  end

  defp finalize_due(time_zone) do
    case Calendar.today(time_zone) do
      {:ok, date} ->
        date
        |> Projects.finalize_due_projects(@batch_size)
        |> Enum.each(&log_failure/1)

      {:error, reason} ->
        Logger.warning("Could not check project deadlines: #{inspect(reason)}")
    end
  end

  defp log_failure({id, {:error, reason}}) when reason != :not_found do
    Logger.warning("Could not finalize overdue project #{id}: #{inspect(reason)}")
  end

  defp log_failure(_result), do: :ok
end
