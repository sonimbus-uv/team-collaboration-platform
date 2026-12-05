defmodule SonimbusFiles.Workers.PendingUploadCleanup do
  @moduledoc false

  use GenServer

  alias SonimbusFiles.Attachments.PendingUploads
  alias SonimbusFiles.Failure
  alias SonimbusFiles.Persistence.Attachments

  @interval_ms :timer.minutes(10)
  @pending_max_age_seconds 24 * 60 * 60
  @batch_size 25

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @impl true
  def init(state) do
    schedule_cleanup()
    {:ok, state}
  end

  @impl true
  def handle_info(:cleanup, state) do
    clean_expired(DateTime.add(DateTime.utc_now(), -@pending_max_age_seconds, :second))
    schedule_cleanup()
    {:noreply, state}
  end

  def clean_expired(cutoff) do
    case Attachments.expired_pending_ids(cutoff, @batch_size) do
      {:ok, attachment_ids} -> Enum.each(attachment_ids, &discard_expired(&1, cutoff))
      {:error, failure} -> Failure.log(failure)
    end
  end

  defp discard_expired(attachment_id, cutoff) do
    case Attachments.with_expired_pending_lock(attachment_id, cutoff, &PendingUploads.discard/1) do
      {:ok, _result} -> :ok
      {:error, failure} -> Failure.log(failure, attachment_id: attachment_id)
    end
  end

  defp schedule_cleanup, do: Process.send_after(self(), :cleanup, @interval_ms)
end
