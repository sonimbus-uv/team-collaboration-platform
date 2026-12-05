defmodule SonimbusFiles.PendingUploadCleanup do
  use GenServer

  import Ecto.Query, only: [from: 2]
  require Logger

  alias SonimbusFiles.{Attachment, Repo, Storage}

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
    expired =
      from attachment in Attachment,
        where: attachment.status == :pending and attachment.inserted_at < ^cutoff

    expired
    |> oldest_batch()
    |> Enum.each(&discard_pending(expired, &1))
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      Logger.warning("Files could not clean pending uploads: #{inspect(error.__struct__)}")
  end

  defp oldest_batch(expired) do
    Repo.all(
      from attachment in expired,
        order_by: [asc: attachment.inserted_at, asc: attachment.id],
        limit: @batch_size,
        select: attachment.id
    )
  end

  defp discard_pending(expired, id) do
    result =
      Repo.transact(fn ->
        query =
          from attachment in expired, where: attachment.id == ^id, lock: "FOR UPDATE SKIP LOCKED"

        case Repo.one(query) do
          nil ->
            {:ok, :skipped}

          attachment ->
            with :ok <- Storage.delete(attachment.object_key) do
              Repo.delete(attachment)
            else
              {:error, :not_found} -> Repo.delete(attachment)
              {:error, _reason} = failure -> failure
            end
        end
      end)

    case result do
      {:ok, _attachment_or_skip} ->
        :ok

      {:error, reason} ->
        Logger.warning("Files could not discard a pending upload: #{inspect(reason)}")
    end
  end

  defp schedule_cleanup, do: Process.send_after(self(), :cleanup, @interval_ms)
end
