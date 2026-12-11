defmodule SonimbusReports.ReportController do
  use Phoenix.Controller, formats: [:json]

  alias SonimbusReports.{
    Access,
    ActivityExport,
    ExportSnapshot,
    MessageExport,
    Messages,
    Participation,
    Tasks
  }

  def health(conn, _params), do: json(conn, %{status: "ok"})

  def messages(conn, %{"group_id" => group_id}) do
    conn = prepare_query(conn)

    with {:ok, {group_id, _account_id}} <- authorize(conn, group_id),
         {:ok, period} <- period(conn),
         {:ok, report} <- Messages.report(group_id, period) do
      conn
      |> put_resp_header("x-report-snapshot", MessageExport.snapshot(group_id, report))
      |> json(report)
    else
      {:error, reason} -> failure(conn, reason)
    end
  end

  def participation(conn, %{"group_id" => group_id}),
    do: query(conn, group_id, "participation", Participation)

  def tasks(conn, %{"group_id" => group_id}), do: query(conn, group_id, "tasks", Tasks)

  defp query(conn, group_id, kind, report_module) do
    conn = prepare_query(conn)

    with {:ok, {group_id, account_id}} <- authorize(conn, group_id),
         {:ok, period} <- period(conn),
         {:ok, report} <- report_module.report(group_id, period),
         {:ok, report} <- enrich_report(report, account_id, group_id),
         {:ok, snapshot} <- ExportSnapshot.store(group_id, kind, report) do
      conn
      |> put_resp_header("x-report-snapshot", snapshot)
      |> json(report)
    else
      {:error, reason} -> failure(conn, reason)
    end
  end

  defp enrich_report(%{members: members} = report, account_id, group_id) do
    ids = Enum.map(members, & &1.user_id)

    with {:ok, names} <- Access.member_names(account_id, group_id, ids) do
      {:ok,
       %{report | members: Enum.map(members, &Map.put(&1, :display_name, names[&1.user_id]))}}
    end
  end

  defp enrich_report(report, _account_id, _group_id), do: {:ok, report}

  def export_participation(conn, params),
    do: export_activity(conn, params, "participation", "participacion")

  def export_tasks(conn, params), do: export_activity(conn, params, "tasks", "tareas")

  defp export_activity(conn, %{"group_id" => group_id, "file_format" => format}, kind, filename) do
    with {:ok, {group_id, _account_id}} <- authorize(conn, group_id),
         {:ok, snapshot} <- snapshot_header(conn),
         {:ok, report} <- ExportSnapshot.restore(group_id, kind, snapshot),
         {:ok, media_type, document} <- ActivityExport.render(kind, format, report) do
      download(
        conn,
        document,
        media_type,
        filename,
        report["start_date"],
        report["end_date"],
        format
      )
    else
      {:error, reason} -> failure(conn, reason)
    end
  end

  defp prepare_query(conn),
    do: conn |> fetch_query_params() |> put_resp_header("cache-control", "no-store")

  defp period(conn),
    do: Messages.validate_period(conn.query_params["start_date"], conn.query_params["end_date"])

  def export_messages(conn, %{"group_id" => group_id, "file_format" => format}) do
    with {:ok, {group_id, _account_id}} <- authorize(conn, group_id),
         {:ok, snapshot} <- snapshot_header(conn),
         {:ok, report} <- MessageExport.restore(group_id, snapshot),
         {:ok, media_type, document} <- MessageExport.render(format, report) do
      download(conn, document, media_type, "mensajes", report.start_date, report.end_date, format)
    else
      {:error, reason} -> failure(conn, reason)
    end
  end

  defp download(conn, document, media_type, filename, start_date, end_date, format) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> send_download({:binary, document},
      filename: "#{filename}-#{start_date}-#{end_date}.#{format}",
      content_type: media_type
    )
  end

  defp authorize(conn, group_id) do
    with {:ok, token} <- bearer(conn),
         {:ok, group_id} <- group_uuid(group_id),
         {:ok, account_id} <- Access.authorize(token, group_id) do
      {:ok, {group_id, account_id}}
    end
  end

  defp snapshot_header(conn) do
    case get_req_header(conn, "x-report-snapshot") do
      [value] when byte_size(value) > 0 -> {:ok, value}
      _ -> {:error, :invalid_snapshot}
    end
  end

  defp bearer(conn) do
    case get_req_header(conn, "authorization") do
      [<<"Bearer ", token::binary>>] when byte_size(token) > 0 -> {:ok, token}
      _ -> {:error, :invalid_session}
    end
  end

  defp group_uuid(group_id) when byte_size(group_id) == 36 do
    case Ecto.UUID.cast(group_id) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, :invalid_group}
    end
  end

  defp group_uuid(_group_id), do: {:error, :invalid_group}

  defp failure(conn, :invalid_group),
    do: problem(conn, 400, "invalid-group", "Invalid group identifier")

  defp failure(conn, :invalid_period),
    do: problem(conn, 400, "invalid-period", "Invalid report period")

  defp failure(conn, :invalid_snapshot),
    do: problem(conn, 400, "invalid-report-snapshot", "Refresh the report before exporting")

  defp failure(conn, :invalid_format),
    do: problem(conn, 400, "invalid-export-format", "Invalid export format")

  defp failure(conn, :forbidden),
    do: problem(conn, 403, "report-forbidden", "Report access denied")

  defp failure(conn, :invalid_session) do
    conn
    |> put_resp_header("www-authenticate", "Bearer")
    |> problem(401, "invalid-session", "Invalid session")
  end

  defp failure(conn, reason)
       when reason in [:unavailable, :storage_unavailable, :collection_time_zone_mismatch],
       do: problem(conn, 503, "report-unavailable", "Report unavailable")

  defp problem(conn, status, type, title) do
    body = Jason.encode!(%{type: "/problems/" <> type, status: status, title: title})

    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type("application/problem+json")
    |> send_resp(status, body)
  end
end
