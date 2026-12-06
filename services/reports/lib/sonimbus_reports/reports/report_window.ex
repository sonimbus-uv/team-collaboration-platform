defmodule SonimbusReports.ReportWindow do
  @moduledoc "Maps calendar report dates to half-open UTC intervals."

  def bounds(period, zone) do
    {midnight(period.first, zone), midnight(Date.add(period.last, 1), zone)}
  end

  def earlier(left, right), do: if(DateTime.compare(left, right) == :gt, do: right, else: left)
  def later(left, right), do: if(DateTime.compare(left, right) == :lt, do: right, else: left)

  defp midnight(date, zone) do
    case DateTime.new(date, ~T[00:00:00], zone) do
      {:ok, instant} -> instant
      {:ambiguous, first, _second} -> first
      {:gap, _previous, first} -> first
    end
    |> DateTime.shift_zone!("Etc/UTC")
  end
end
