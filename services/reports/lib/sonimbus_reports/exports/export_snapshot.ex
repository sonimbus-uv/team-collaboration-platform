defmodule SonimbusReports.ExportSnapshot do
  use Ecto.Schema
  import Ecto.Query

  alias SonimbusReports.{Repo, StorageError}

  @max_age 900
  @primary_key {:id, :binary_id, autogenerate: true}
  @schema_prefix "reports"
  schema "export_snapshots" do
    field(:group_id, :binary_id)
    field(:kind, :string)
    field(:report, :map)
    field(:expires_at, :utc_datetime_usec)
  end

  def store(group_id, kind, report) do
    now = DateTime.utc_now()

    with {:ok, snapshot} <-
           Repo.insert(%__MODULE__{
             group_id: group_id,
             kind: kind,
             report: report,
             expires_at: DateTime.add(now, @max_age, :second)
           }) do
      {:ok, snapshot.id}
    end
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      StorageError.unavailable(:store_export_snapshot, error, __STACKTRACE__)
  end

  def restore(group_id, kind, snapshot_id) do
    with {:ok, id} <- Ecto.UUID.cast(snapshot_id),
         %__MODULE__{report: report} <- find_live(id, group_id, kind) do
      {:ok, report}
    else
      _ -> {:error, :invalid_snapshot}
    end
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      StorageError.unavailable(:restore_export_snapshot, error, __STACKTRACE__)
  end

  def purge_expired do
    now = DateTime.utc_now()
    Repo.delete_all(from(snapshot in __MODULE__, where: snapshot.expires_at <= ^now))
    :ok
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      StorageError.unavailable(:purge_export_snapshots, error, __STACKTRACE__)
  end

  defp find_live(id, group_id, kind) do
    now = DateTime.utc_now()

    Repo.one(
      from(snapshot in __MODULE__,
        where:
          snapshot.id == ^id and snapshot.group_id == ^group_id and
            snapshot.kind == ^kind and snapshot.expires_at > ^now
      )
    )
  end
end
