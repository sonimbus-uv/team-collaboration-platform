defmodule SonimbusReports.ExportDate do
  @moduledoc false

  def format(nil, _zone), do: nil
  def format(%Date{} = date, _zone), do: Calendar.strftime(date, "%d/%m/%Y")

  def format(%DateTime{} = time, zone) do
    time |> DateTime.shift_zone!(zone) |> DateTime.to_date() |> format(zone)
  end

  def format(value, zone) when is_binary(value) do
    with {:error, _reason} <- Date.from_iso8601(value),
         {:ok, time, _offset} <- DateTime.from_iso8601(value) do
      format(time, zone)
    else
      {:ok, date} -> format(date, zone)
      {:error, _reason} -> nil
    end
  end
end
