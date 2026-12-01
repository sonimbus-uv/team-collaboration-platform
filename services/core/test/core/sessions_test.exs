defmodule Core.SessionsTest do
  use ExUnit.Case, async: true

  alias Core.Sessions

  test "a revoked session is reported until its tombstone expires" do
    sid = Ecto.UUID.generate()

    refute Sessions.revoked?(sid)
    assert :ok = Sessions.revoke(sid, System.system_time(:second) + 900)
    assert Sessions.revoked?(sid)
  end

  test "an expired tombstone no longer counts and is swept" do
    sid = Ecto.UUID.generate()

    Sessions.revoke(sid, System.system_time(:second) - 7_200)
    refute Sessions.revoked?(sid)

    send(Sessions, :sweep)
    :sys.get_state(Sessions)
    assert :ets.lookup(Sessions, sid) == []
  end

  test "revoking twice is harmless" do
    sid = Ecto.UUID.generate()
    expires_at = System.system_time(:second) + 900

    assert :ok = Sessions.revoke(sid, expires_at)
    assert :ok = Sessions.revoke(sid, expires_at)
    assert Sessions.revoked?(sid)
  end

  test "a non-binary session id is never revoked" do
    refute Sessions.revoked?(nil)
  end
end
