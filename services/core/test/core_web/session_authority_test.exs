defmodule CoreWeb.SessionAuthorityTest do
  use CoreWeb.ChannelCase, async: false

  import Core.AccessTokenHelpers
  import Phoenix.ConnTest, only: [build_conn: 0, get: 2, json_response: 2]
  import Plug.Conn, only: [put_req_header: 3]

  alias Core.Sessions.Authority
  alias CoreWeb.UserSocket

  @endpoint CoreWeb.Endpoint

  setup do
    previous = Application.get_env(:core, Authority)

    Application.put_env(:core, Authority, %{
      url: "https://127.0.0.1:1/internal/v1/sessions/check",
      credential: "svc_" <> String.duplicate("A", 43),
      ca_file: nil
    })

    on_exit(fn ->
      if previous do
        Application.put_env(:core, Authority, previous)
      else
        Application.delete_env(:core, Authority)
      end
    end)
  end

  test "a valid JWT without a known session becomes unavailable when Auth cannot be reached" do
    token = Ecto.UUID.generate() |> valid_claims() |> sign()

    conn =
      build_conn()
      |> put_req_header("authorization", "Bearer " <> token)
      |> get("/api/v1/groups")

    assert json_response(conn, 503)["type"] =~ "auth-unavailable"
    assert {:error, :unauthorized} = connect(UserSocket, %{}, connect_info: %{auth_token: token})
  end

  test "the watcher closes an already-connected transport when it cannot revalidate" do
    claims = %{
      session_id: Ecto.UUID.generate(),
      user_id: Ecto.UUID.generate(),
      expires_at: System.system_time(:second) + 900
    }

    assert :ok = Core.Sessions.watch_socket(claims, self())
    assert_receive :socket_drain, 5_000
  end

  test "a temporary loss of the session cache fails closed" do
    assert :ok = Supervisor.terminate_child(Core.Supervisor, Core.Sessions)

    on_exit(fn ->
      assert {:ok, _pid} = Supervisor.restart_child(Core.Supervisor, Core.Sessions)
    end)

    assert {:error, :unavailable} =
             Core.Sessions.authorize(%{
               session_id: Ecto.UUID.generate(),
               user_id: Ecto.UUID.generate()
             })
  end
end
