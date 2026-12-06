defmodule SonimbusReports.MessageExport do
  @moduledoc "Signs the displayed report and renders its portable formats."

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
        date,
        coverage,
        count,
        report.start_date,
        report.end_date,
        report.time_zone,
        timestamp(report.collection_started_at)
      ],
      ","
    ) <> "\r\n"
  end

  defp pdf(report) do
    Pdf.build([size: :a4, compress: false], fn document ->
      document
      |> Pdf.set_info(title: "Reporte de mensajes")
      |> Pdf.set_font("Helvetica", 18)
      |> Pdf.text_at({48, 790}, "Reporte de mensajes")
      |> Pdf.set_font("Helvetica", 11)
      |> Pdf.text_at({48, 764}, "Periodo: #{report.start_date} a #{report.end_date}")
      |> Pdf.text_at({48, 747}, "Zona horaria: #{report.time_zone}")
      |> Pdf.text_at(
        {48, 730},
        "Inicio de recopilación: #{display(report.collection_started_at)}"
      )
      |> draw_days(report.days)
      |> Pdf.text_at({48, 169}, "Total: #{display(report.total)}")
      |> Pdf.export()
    end)
  end

  defp draw_days(document, days) do
    document = draw_row(document, 700, "Fecha", "Cobertura", "Mensajes")

    days
    |> Enum.with_index()
    |> Enum.reduce(document, fn {day, index}, page ->
      draw_row(
        page,
        681 - 16 * index,
        Date.to_iso8601(day.date),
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
  defp display(%DateTime{} = datetime), do: DateTime.to_iso8601(datetime)
  defp display(value), do: to_string(value)

  defp timestamp(nil), do: ""
  defp timestamp(datetime), do: DateTime.to_iso8601(datetime)
end
