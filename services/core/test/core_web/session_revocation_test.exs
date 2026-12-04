defmodule CoreWeb.SessionRevocationTest do
  use CoreWeb.ChannelCase, async: true

  import Core.Fixtures
  import Core.AccessTokenHelpers
  import Phoenix.ConnTest, only: [build_conn: 0, get: 2, json_response: 2]
  import Plug.Conn, only: [put_req_header: 3]

  alias Core.Sessions
  alias CoreWeb.UserSocket

  @endpoint CoreWeb.Endpoint

  defp token_with_sid(user, sid) do
    user |> valid_claims() |> Map.put("sid", sid) |> sign()
  end

  defp request(token) do
    build_conn()
    |> put_req_header("authorization", "Bearer " <> token)
    |> get("/api/v1/groups")
  end

  test "HTTP rejects a token whose session was revoked and keeps accepting others" do
    user = user_id()
    sid = Ecto.UUID.generate()
    other_sid = Ecto.UUID.generate()

    assert request(token_with_sid(user, sid)).status == 200

    Sessions.revoke(sid, System.system_time(:second) + 900)

    revoked = request(token_with_sid(user, sid))
    assert revoked.status == 401
    assert json_response(revoked, 401)["type"] =~ "unauthorized"
    assert request(token_with_sid(user, other_sid)).status == 200
  end

  test "the WebSocket refuses a revoked session and accepts a live one" do
    user = user_id()
    sid = Ecto.UUID.generate()
    Sessions.revoke(sid, System.system_time(:second) + 900)

    assert {:error, :unauthorized} =
             connect(UserSocket, %{}, connect_info: %{auth_token: token_with_sid(user, sid)})

    assert {:ok, _socket} =
             connect(UserSocket, %{},
               connect_info: %{auth_token: token_with_sid(user, Ecto.UUID.generate())}
             )
  end

  test "a socket is identified by its session so a revocation closes only that session" do
    user = user_id()
    sid = Ecto.UUID.generate()

    {:ok, socket} =
      connect(UserSocket, %{}, connect_info: %{auth_token: token_with_sid(user, sid)})

    assert UserSocket.id(socket) == "user_socket:#{sid}"
  end
end
