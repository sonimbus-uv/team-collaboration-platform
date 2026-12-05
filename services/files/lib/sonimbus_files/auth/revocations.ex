defmodule SonimbusFiles.Auth.Revocations do
  use GenServer

  import Ecto.Query
  require Logger

  alias SonimbusFiles.Repo

  @purge_interval_ms :timer.hours(1)
  @retention_seconds :timer.hours(1) |> div(1000)

  defmodule Record do
    use Ecto.Schema

    @schema_prefix "files"
    @primary_key {:session_id, :binary_id, autogenerate: false}
    schema "session_revocations" do
      field :expires_at, :utc_datetime_usec
    end
  end

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  def ensure_active(session_id) do
    if revoked?(session_id), do: {:error, :unauthorized}, else: :ok
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      report_database_error("check session revocation", error)
  end

  def record(session_id, expiration) do
    expiration = DateTime.from_unix!(DateTime.to_unix(expiration, :microsecond), :microsecond)

    Repo.transact(fn ->
      lock_session(session_id)

      Repo.insert_all(
        Record,
        [%{session_id: session_id, expires_at: expiration}],
        on_conflict: :nothing,
        conflict_target: [:session_id]
      )

      {:ok, :recorded}
    end)
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      report_database_error("record session revocation", error)
  end

  def mark_ready(attachment, session_id) do
    Repo.transact(fn ->
      lock_session(session_id)

      with :ok <- ensure_active(session_id) do
        attachment |> Ecto.Changeset.change(status: :ready) |> Repo.update()
      end
    end)
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      report_database_error("mark upload ready", error)
  end

  defp revoked?(session_id) do
    Repo.exists?(from revocation in Record, where: revocation.session_id == ^session_id)
  end

  defp lock_session(session_id) do
    Ecto.Adapters.SQL.query!(Repo, "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
      "files:session:" <> session_id
    ])
  end

  @impl true
  def init(_opts) do
    schedule_purge()
    {:ok, nil}
  end

  @impl true
  def handle_info(:purge, state) do
    purge_expired()
    schedule_purge()
    {:noreply, state}
  end

  defp purge_expired do
    cutoff = DateTime.add(DateTime.utc_now(), -@retention_seconds, :second)
    Repo.delete_all(from revocation in Record, where: revocation.expires_at < ^cutoff)
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      report_database_error("purge expired session revocations", error)
  end

  defp schedule_purge, do: Process.send_after(self(), :purge, @purge_interval_ms)

  defp report_database_error(operation, error) do
    Logger.warning("Files could not #{operation}: #{inspect(error.__struct__)}")
    {:error, :unavailable}
  end
end
