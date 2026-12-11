defmodule SonimbusReports.ReportControllerTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Plug.Conn
  import ExUnit.CaptureLog

  alias Ecto.Adapters.SQL.Sandbox

  alias SonimbusReports.{
    Endpoint,
    ExportSnapshot,
    Messages,
    Repo,
    Tasks,
    TestPermissions,
    TestSession
  }

  @endpoint Endpoint
  @allowed "33333333-3333-4333-8333-333333333333"
  @forbidden "44444444-4444-4444-8444-444444444444"
  @core_down "55555555-5555-4555-8555-555555555555"

  setup do
    Application.put_env(:sonimbus_reports, :session_checker, TestSession)
    Application.put_env(:sonimbus_reports, :permissions_checker, TestPermissions)

    on_exit(fn ->
      Application.delete_env(:sonimbus_reports, :session_checker)
      Application.delete_env(:sonimbus_reports, :permissions_checker)
    end)

    :ok
  end

  test "health exposes only service status" do
    assert build_conn() |> get("/health") |> json_response(200) == %{"status" => "ok"}
  end

  test "active session and allowed group return an uncovered day when collection has not started" do
    assert :ok = Sandbox.checkout(Repo)

    assert %{
             "time_zone" => "America/Mexico_City",
             "days" => [%{"date" => "2026-11-21", "coverage" => "none", "count" => nil}]
           } = request(@allowed, "active") |> json_response(200)
  end

  test "rejects missing and inactive sessions with 401" do
    assert %{status: 401} = get(build_conn(), path(@allowed))
    assert_problem(request(@allowed, "inactive"), 401, "invalid-session")
  end

  test "rejects denied group access with 403" do
    assert_problem(request(@forbidden, "active"), 403, "report-forbidden")
  end

  test "returns 503 for unavailable or missing integrations" do
    assert_problem(request(@allowed, "auth-down"), 503, "report-unavailable")
    assert_problem(request(@core_down, "active"), 503, "report-unavailable")

    Application.delete_env(:sonimbus_reports, :permissions_checker)
    assert_problem(request(@allowed, "active"), 503, "report-unavailable")

    Application.delete_env(:sonimbus_reports, :session_checker)
    assert_problem(request(@allowed, "active"), 503, "report-unavailable")
  end

  test "correlates dependency failures with the request without logging credentials" do
    request_id = "reports-test-operation-123"

    log =
      capture_log(fn ->
        conn =
          build_conn()
          |> put_req_header("x-request-id", request_id)
          |> put_req_header("authorization", "Bearer auth-down")
          |> get(path(@allowed))

        assert_problem(conn, 503, "report-unavailable")
        assert get_resp_header(conn, "x-request-id") == [request_id]
      end)

    assert log =~ "Reports authorization dependency unavailable"
    assert log =~ "operation=check_session"
    assert log =~ "request_id=#{request_id}"
    refute log =~ "Bearer"
    refute log =~ "auth-down"
    refute log =~ @allowed
  end

  test "invalid periods produce a documented problem response" do
    conn =
      build_conn()
      |> put_req_header("authorization", "Bearer active")
      |> get("/api/v1/groups/#{@allowed}/reports/messages?start_date=2026-11-31")

    assert_problem(conn, 400, "invalid-period")
  end

  test "exports the displayed snapshot after a late message changes the live report" do
    assert :ok = Sandbox.checkout(Repo)
    assert :ok = Messages.start_collection(~U[2026-11-21 06:00:00Z])

    query = request(@allowed, "active")
    assert %{"total" => 0} = json_response(query, 200)
    assert [snapshot] = get_resp_header(query, "x-report-snapshot")

    assert {:ok, :recorded} =
             Messages.ingest(%{
               "type" => "message.created",
               "version" => 1,
               "event_id" => Ecto.UUID.generate(),
               "payload" => %{
                 "group_id" => @allowed,
                 "message_id" => Ecto.UUID.generate(),
                 "occurred_at" => "2026-11-21T12:00:00Z"
               }
             })

    assert %{"total" => 1} = @allowed |> request("active") |> json_response(200)

    csv = export(@allowed, "csv", snapshot)
    assert ["attachment;" <> _] = get_resp_header(csv, "content-disposition")
    assert response(csv, 200) =~ "day,21/11/2026,full,0,21/11/2026,21/11/2026"
    assert response(csv, 200) =~ "total,,,0,21/11/2026,21/11/2026"

    pdf = export(@allowed, "pdf", snapshot)
    assert ["application/pdf" <> _] = get_resp_header(pdf, "content-type")
    assert <<"%PDF-", _::binary>> = response(pdf, 200)
    assert response(pdf, 200) =~ "Total: 0"

    assert_problem(
      export(@allowed, "csv", snapshot <> "tampered"),
      400,
      "invalid-report-snapshot"
    )

    assert_problem(export(@forbidden, "csv", snapshot), 403, "report-forbidden")
  end

  test "uses a compact snapshot at the range limit and distinguishes uncovered days in CSV" do
    assert :ok = Sandbox.checkout(Repo)

    conn =
      build_conn()
      |> put_req_header("authorization", "Bearer active")
      |> get(
        "/api/v1/groups/#{@allowed}/reports/messages?start_date=2026-11-01&end_date=2026-12-01"
      )

    assert %{"total" => nil, "days" => days} = json_response(conn, 200)
    assert length(days) == 31
    assert [snapshot] = get_resp_header(conn, "x-report-snapshot")
    assert byte_size(snapshot) < 2_048
    assert response(export(@allowed, "csv", snapshot), 200) =~ "day,01/11/2026,none,,"
  end

  test "participation and tasks require the current group permission" do
    assert :ok = Sandbox.checkout(Repo)

    for kind <- ["participation", "tasks"] do
      assert_problem(metric(@allowed, kind, "inactive"), 401, "invalid-session")
      assert_problem(metric(@forbidden, kind, "active"), 403, "report-forbidden")
      assert %{"coverage" => "none"} = @allowed |> metric(kind, "active") |> json_response(200)
    end
  end

  test "activity exports retain the displayed snapshot and recheck permission" do
    assert :ok = Sandbox.checkout(Repo)
    assert :ok = Messages.start_collection(~U[2026-11-21 06:00:00Z])

    assert {:ok, :recorded} =
             Tasks.ingest(%{
               "type" => "task.reporting_baseline",
               "version" => 1,
               "event_id" => Ecto.UUID.generate(),
               "payload" => %{
                 "group_id" => @allowed,
                 "observed_at" => "2026-11-21T06:00:00Z",
                 "tasks" => []
               }
             })

    snapshots =
      Map.new(["tasks", "participation"], fn kind ->
        query = metric(@allowed, kind, "active")
        assert %{"coverage" => "full"} = json_response(query, 200)
        assert [snapshot] = get_resp_header(query, "x-report-snapshot")
        assert byte_size(snapshot) == 36
        {kind, snapshot}
      end)

    actor_id = Ecto.UUID.generate()

    assert {:ok, :recorded} =
             Tasks.ingest(%{
               "type" => "task.reporting_updated",
               "version" => 1,
               "event_id" => Ecto.UUID.generate(),
               "payload" => %{
                 "group_id" => @allowed,
                 "task_id" => Ecto.UUID.generate(),
                 "actor_id" => actor_id,
                 "occurred_at" => "2026-11-21T12:00:00Z",
                 "operation" => "created",
                 "status" => "pending",
                 "task_version" => 1
               }
             })

    assert %{"total" => 1} = @allowed |> metric("tasks", "active") |> json_response(200)

    participation = metric(@allowed, "participation", "active")

    assert %{
             "members" => [%{"user_id" => ^actor_id, "display_name" => "Ana López"}],
             "totals" => %{"tasks_created" => 1}
           } = json_response(participation, 200)

    [named_snapshot] = get_resp_header(participation, "x-report-snapshot")
    csv = @allowed |> export("csv", named_snapshot, "participation") |> response(200)
    assert csv =~ "member,Ana López,"
    assert csv =~ "21/11/2026"
    refute csv =~ actor_id

    for {kind, total} <- [{"tasks", "total,,0,"}, {"participation", "total,,0,0,0,"}] do
      snapshot = Map.fetch!(snapshots, kind)
      csv = export(@allowed, "csv", snapshot, kind)
      assert response(csv, 200) =~ total
      assert ["attachment;" <> _] = get_resp_header(csv, "content-disposition")
      assert <<"%PDF-", _::binary>> = response(export(@allowed, "pdf", snapshot, kind), 200)

      assert_problem(export(@forbidden, "csv", snapshot, kind), 403, "report-forbidden")
      assert_problem(export(@allowed, "xlsx", snapshot, kind), 400, "invalid-export-format")
    end

    tasks_snapshot = snapshots["tasks"]

    assert_problem(
      export(@allowed, "csv", tasks_snapshot, "participation"),
      400,
      "invalid-report-snapshot"
    )

    snapshot = Repo.get!(ExportSnapshot, tasks_snapshot)

    snapshot
    |> Ecto.Changeset.change(expires_at: DateTime.add(DateTime.utc_now(), -1))
    |> Repo.update!()

    assert_problem(
      export(@allowed, "csv", tasks_snapshot, "tasks"),
      400,
      "invalid-report-snapshot"
    )

    assert :ok = ExportSnapshot.purge_expired()
    assert is_nil(Repo.get(ExportSnapshot, tasks_snapshot))
  end

  test "participation PDF paginates and includes every member and the final total" do
    assert :ok = Sandbox.checkout(Repo)

    members =
      Enum.map(1..80, fn number ->
        %{
          user_id: Ecto.UUID.generate(),
          display_name: "Persona #{number} del grupo",
          messages: 1,
          tasks_created: 0,
          task_status_changes: 0
        }
      end)

    assert {:ok, snapshot} =
             ExportSnapshot.store(@allowed, "participation", %{
               start_date: ~D[2026-11-21],
               end_date: ~D[2026-11-21],
               time_zone: "America/Mexico_City",
               coverage: :full,
               members: members,
               unattributed_messages: 0,
               totals: %{messages: 80, tasks_created: 0, task_status_changes: 0}
             })

    pdf = @allowed |> export("pdf", snapshot, "participation") |> response(200)
    assert pdf =~ "/Count 3"
    assert Enum.all?(members, &(pdf =~ &1.display_name))
    refute Enum.any?(members, &(pdf =~ &1.user_id))
    assert pdf =~ "21/11/2026"
    assert pdf =~ "Total"
  end

  defp metric(group_id, kind, token) do
    build_conn()
    |> put_req_header("authorization", "Bearer " <> token)
    |> get("/api/v1/groups/#{group_id}/reports/#{kind}?start_date=2026-11-21&end_date=2026-11-21")
  end

  defp export(group_id, format, snapshot, kind \\ "messages") do
    build_conn()
    |> put_req_header("authorization", "Bearer active")
    |> put_req_header("x-report-snapshot", snapshot)
    |> post("/api/v1/groups/#{group_id}/reports/#{kind}/export/#{format}")
  end

  defp request(group_id, token) do
    build_conn()
    |> put_req_header("authorization", "Bearer " <> token)
    |> get(path(group_id))
  end

  defp path(group_id),
    do: "/api/v1/groups/#{group_id}/reports/messages?start_date=2026-11-21&end_date=2026-11-21"

  defp assert_problem(conn, status, type) do
    assert %{status: ^status} = conn
    assert [content_type] = get_resp_header(conn, "content-type")
    assert String.starts_with?(content_type, "application/problem+json")
    assert get_resp_header(conn, "cache-control") == ["no-store"]
    assert %{"type" => "/problems/" <> ^type, "status" => ^status} = Jason.decode!(conn.resp_body)
  end
end
