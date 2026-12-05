defmodule SonimbusFiles.Persistence.SessionRevocations do
  @moduledoc false

  import Ecto.Query

  alias Ecto.Adapters.SQL
  alias SonimbusFiles.Persistence.Repo
  alias SonimbusFiles.Persistence.SessionRevocation

  def revoked?(session_id) do
    Repo.with_failure_context(:check_session_revocation, fn ->
      query = from revocation in SessionRevocation, where: revocation.session_id == ^session_id
      {:ok, Repo.exists?(query)}
    end)
  end

  def record(session_id, expiration) do
    with_lock(session_id, :record_session_revocation, fn ->
      Repo.insert_all(
        SessionRevocation,
        [%{session_id: session_id, expires_at: expiration}],
        on_conflict: :nothing,
        conflict_target: [:session_id]
      )

      {:ok, :recorded}
    end)
  end

  def with_lock(session_id, operation, action) do
    Repo.with_failure_context(operation, fn ->
      Repo.transact(fn ->
        SQL.query!(Repo, "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
          "files:session:" <> session_id
        ])

        action.()
      end)
    end)
  end

  def purge_before(cutoff) do
    Repo.with_failure_context(:purge_session_revocations, fn ->
      query = from revocation in SessionRevocation, where: revocation.expires_at < ^cutoff
      {deleted_count, _records} = Repo.delete_all(query)
      {:ok, deleted_count}
    end)
  end
end
