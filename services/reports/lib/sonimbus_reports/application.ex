defmodule SonimbusReports.Application do
  use Application

  @impl true
  def start(_type, _args) do
    unless Tzdata.zone_exists?(Application.fetch_env!(:sonimbus_reports, :time_zone)) do
      raise ArgumentError, "REPORTS_TIME_ZONE must be a known IANA time zone"
    end

    Supervisor.start_link([SonimbusReports.Repo, SonimbusReports.Endpoint],
      strategy: :one_for_one,
      name: SonimbusReports.Supervisor
    )
  end
end
