defmodule SonimbusReports.ReportController do
  use Phoenix.Controller, formats: [:json]

  alias SonimbusReports.{Access, Messages}

  def health(conn, _params), do: json(conn, %{status: "ok"})

  def messages(conn, %{"group_id" => group_id}) do
    conn = conn |> fetch_query_params() |> put_resp_header("cache-control", "no-store")
    start_date = conn.query_params["start_date"]
    end_date = conn.query_params["end_date"]

    with {:ok, token} <- bearer(conn),
         {:ok, group_id} <- group_uuid(group_id),
         :ok <- Access.authorize(token, group_id),
         {:ok, period} <- Messages.validate_period(start_date, end_date),
         {:ok, report} <- Messages.report(group_id, period) do
      json(conn, report)
    else
      {:error, :invalid_group} -> problem(conn, 400, "invalid-group", "Invalid group identifier")
      {:error, :invalid_period} -> problem(conn, 400, "invalid-period", "Invalid report period")
      {:error, :invalid_session} -> unauthorized(conn)
      {:error, :forbidden} -> problem(conn, 403, "report-forbidden", "Report access denied")
      {:error, _reason} -> unavailable(conn)
    end
  rescue
    _error in [DBConnection.ConnectionError, Postgrex.Error] -> unavailable(conn)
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

  defp unauthorized(conn) do
    conn
    |> put_resp_header("www-authenticate", "Bearer")
    |> problem(401, "invalid-session", "Invalid session")
  end

  defp unavailable(conn),
    do: problem(conn, 503, "report-unavailable", "Report unavailable")

  defp problem(conn, status, type, title) do
    body = Jason.encode!(%{type: "/problems/" <> type, status: status, title: title})

    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type("application/problem+json")
    |> send_resp(status, body)
  end
end
