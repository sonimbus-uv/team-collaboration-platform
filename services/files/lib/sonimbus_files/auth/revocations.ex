defmodule SonimbusFiles.Auth.Revocations do
  @moduledoc false

  alias SonimbusFiles.Repositories.SessionRevocations

  def ensure_active(session_id) do
    case SessionRevocations.revoked?(session_id) do
      {:ok, false} -> :ok
      {:ok, true} -> {:error, :unauthorized}
      {:error, _reason} = failure -> failure
    end
  end

  def record(session_id, expiration) do
    normalized_expiration =
      DateTime.from_unix!(DateTime.to_unix(expiration, :microsecond), :microsecond)

    SessionRevocations.record(session_id, normalized_expiration)
  end

  def with_active_session(session_id, action) do
    SessionRevocations.with_lock(session_id, :finalize_attachment, fn ->
      with :ok <- ensure_active(session_id), do: action.()
    end)
  end
end
