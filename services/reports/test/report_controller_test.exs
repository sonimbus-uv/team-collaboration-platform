defmodule SonimbusReports.ReportControllerTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias SonimbusReports.{Endpoint, Repo, TestPermissions, TestSession}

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

  test "invalid periods produce a documented problem response" do
    conn =
      build_conn()
      |> put_req_header("authorization", "Bearer active")
      |> get("/api/v1/groups/#{@allowed}/reports/messages?start_date=2026-11-31")

    assert_problem(conn, 400, "invalid-period")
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
