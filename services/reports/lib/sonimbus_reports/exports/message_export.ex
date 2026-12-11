defmodule SonimbusReports.MessageExport do
  @moduledoc "Signs the displayed report and renders its portable formats."

  alias SonimbusReports.ExportDate

  @salt "message-report-export-v1"
  @max_age 900

  def snapshot(group_id, report) do
    compact = Map.update!(report, :days, &Enum.map(&1, fn day -> {day.coverage, day.count} end))
    Phoenix.Token.sign(secret(), @salt, {group_id, compact})
  end

  def restore(group_id, snapshot) do
    case Phoenix.Token.verify(secret(), @salt, snapshot, max_age: @max_age) do
      {:ok, {^group_id, report}} -> {:ok, expand_days(report)}
      _ -> {:error, :invalid_snapshot}
    end
  end

  def render("csv", report), do: {:ok, "text/csv", csv(report)}
  def render("pdf", report), do: {:ok, "application/pdf", pdf(report)}
  def render(_format, _report), do: {:error, :invalid_format}

  defp secret, do: Application.fetch_env!(:sonimbus_reports, :export_secret)

  defp expand_days(report) do
    days =
      Date.range(report.start_date, report.end_date)
      |> Enum.zip_with(report.days, fn date, {coverage, count} ->
        %{date: date, coverage: coverage, count: count}
      end)

    %{report | days: days}
  end

  defp csv(report) do
    header =
      "row_type,date,coverage,count,start_date,end_date,time_zone,collection_started_at\r\n"

    rows =
      Enum.map(report.days, fn day ->
        csv_row("day", day.date, day.coverage, day.count, report)
      end)

    IO.iodata_to_binary([header, rows, csv_row("total", nil, nil, report.total, report)])
  end

  defp csv_row(type, date, coverage, count, report) do
    Enum.join(
      [
        type,
        ExportDate.format(date, report.time_zone),
        coverage,
        count,
        ExportDate.format(report.start_date, report.time_zone),
        ExportDate.format(report.end_date, report.time_zone),
        report.time_zone,
        ExportDate.format(report.collection_started_at, report.time_zone)
      ],
      ","
    ) <> "\r\n"
  end

  defp pdf(report) do
    start_date = ExportDate.format(report.start_date, report.time_zone)
    end_date = ExportDate.format(report.end_date, report.time_zone)
    collected_on = ExportDate.format(report.collection_started_at, report.time_zone)

    Pdf.build([size: :a4, compress: false], fn document ->
      document
      |> Pdf.set_info(title: "Reporte de mensajes")
      |> Pdf.set_font("Helvetica", 18)
      |> Pdf.text_at({48, 790}, "Reporte de mensajes")
      |> Pdf.set_font("Helvetica", 11)
      |> Pdf.text_at({48, 764}, "Periodo: #{start_date} a #{end_date}")
      |> Pdf.text_at({48, 747}, "Zona horaria: #{report.time_zone}")
      |> Pdf.text_at(
        {48, 730},
        "Inicio de recopilación: #{display(collected_on)}"
      )
      |> draw_days(report.days, report.time_zone)
      |> Pdf.text_at({48, 169}, "Total: #{display(report.total)}")
      |> Pdf.export()
    end)
  end

  defp draw_days(document, days, time_zone) do
    document = draw_row(document, 700, "Fecha", "Cobertura", "Mensajes")

    days
    |> Enum.with_index()
    |> Enum.reduce(document, fn {day, index}, page ->
      draw_row(
        page,
        681 - 16 * index,
        ExportDate.format(day.date, time_zone),
        coverage(day.coverage),
        display(day.count)
      )
    end)
  end

  defp draw_row(document, y, date, coverage, count) do
    document
    |> Pdf.text_at({48, y}, date)
    |> Pdf.text_at({177, y}, coverage)
    |> Pdf.text_at({337, y}, count)
  end

  defp coverage(:none), do: "Sin cobertura"
  defp coverage(:partial), do: "Parcial"
  defp coverage(:full), do: "Completa"

  defp display(nil), do: "Sin datos"
  defp display(value), do: to_string(value)
end
