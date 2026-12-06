defmodule SonimbusReports.ActivityExport do
  @moduledoc "Renders participation and task status snapshots in CSV and PDF."

  @rows_per_page 34
  @statuses [
    {"pending", "Pendientes"},
    {"in_progress", "En progreso"},
    {"done", "Completadas"}
  ]

  def render(kind, "csv", report) do
    table = table(kind, report)

    metadata_columns = ~w(start_date end_date time_zone coverage observed_from observed_until)
    metadata = Enum.map(metadata_columns, &report[&1])

    csv =
      [
        csv_row(table.columns ++ metadata_columns)
        | Enum.map(table.rows, fn {values, _labels} -> csv_row(values ++ metadata) end)
      ]
      |> IO.iodata_to_binary()

    {:ok, "text/csv", csv}
  end

  def render(kind, "pdf", report) do
    table = table(kind, report)

    pdf =
      Pdf.build([size: :a4, compress: false], fn document ->
        document
        |> Pdf.set_info(title: table.title)
        |> draw_pages(table, report)
        |> Pdf.export()
      end)

    {:ok, "application/pdf", pdf}
  end

  def render(_kind, _format, _report), do: {:error, :invalid_format}

  defp table("participation", report) do
    members =
      Enum.map(report["members"], fn member ->
        counts = participation_counts(member)
        {["member", member["user_id"] | counts], [member["user_id"] | counts]}
      end)

    unattributed = report["unattributed_messages"]
    totals = participation_counts(report["totals"])

    %{
      title: "Reporte de participación",
      columns: ~w(row_type user_id messages tasks_created task_status_changes),
      headings: ["Miembro", "Mensajes", "Creaciones", "Cambios de estado"],
      positions: [48, 262, 345, 430],
      rows:
        members ++
          [
            {["unattributed", nil, unattributed, nil, nil],
             ["Mensajes sin autor", unattributed, nil, nil]},
            {["total", nil | totals], ["Total" | totals]}
          ]
    }
  end

  defp table("tasks", report) do
    statuses =
      Enum.map(@statuses, fn {status, label} ->
        count = get_in(report, ["statuses", status])
        {["status", status, count], [label, count]}
      end)

    %{
      title: "Reporte de tareas por estado",
      columns: ~w(row_type status count),
      headings: ["Estado", "Tareas"],
      positions: [48, 300],
      rows: statuses ++ [{["total", nil, report["total"]], ["Total", report["total"]]}]
    }
  end

  defp participation_counts(counts) do
    [counts["messages"], counts["tasks_created"], counts["task_status_changes"]]
  end

  defp csv_row(fields), do: [Enum.intersperse(Enum.map(fields, &csv_field/1), ","), "\r\n"]

  defp csv_field(value) do
    value = to_string(value)

    if String.contains?(value, [",", "\"", "\r", "\n"]) do
      ["\"", String.replace(value, "\"", "\"\""), "\""]
    else
      value
    end
  end

  defp draw_pages(document, table, report) do
    table.rows
    |> Enum.chunk_every(@rows_per_page)
    |> Enum.with_index()
    |> Enum.reduce(document, fn {rows, index}, document ->
      page = if index == 0, do: document, else: Pdf.add_page(document)
      draw_page(page, table, report, rows)
    end)
  end

  defp draw_page(document, table, report, rows) do
    document =
      document
      |> Pdf.set_font("Helvetica", 18)
      |> Pdf.text_at({48, 790}, table.title)
      |> Pdf.set_font("Helvetica", 11)
      |> Pdf.text_at({48, 764}, "Periodo: #{report["start_date"]} a #{report["end_date"]}")
      |> Pdf.text_at({48, 747}, "Zona horaria: #{report["time_zone"]}")
      |> Pdf.text_at({48, 730}, "Cobertura: #{coverage(report["coverage"])}")
      |> Pdf.text_at({48, 713}, "Desde: #{display(report["observed_from"])}")
      |> Pdf.text_at({48, 696}, "Hasta: #{display(report["observed_until"])}")
      |> Pdf.set_font("Helvetica", 9)
      |> draw_row(670, table.positions, table.headings)

    rows
    |> Enum.with_index()
    |> Enum.reduce(document, fn {{_values, labels}, index}, page ->
      draw_row(page, 652 - 16 * index, table.positions, labels)
    end)
  end

  defp draw_row(document, y, positions, values) do
    positions
    |> Enum.zip(values)
    |> Enum.reduce(document, fn {x, value}, page -> Pdf.text_at(page, {x, y}, display(value)) end)
  end

  defp coverage("none"), do: "Sin cobertura"
  defp coverage("partial"), do: "Parcial"
  defp coverage("full"), do: "Completa"

  defp display(nil), do: "Sin datos"
  defp display(value), do: to_string(value)
end
