defmodule SonimbusReports.Application do
  @moduledoc false

  use Application

  alias Sonimbus.AccessTokens.JWKS
  alias SonimbusReports.{Endpoint, ExportCleanup, MessageConsumer, Repo}
  alias SonimbusReports.Access.AuthSession

  @impl true
  def start(_type, _args) do
    unless Tzdata.zone_exists?(Application.fetch_env!(:sonimbus_reports, :time_zone)) do
      raise ArgumentError, "REPORTS_TIME_ZONE must be a known IANA time zone"
    end

    children = [Repo, ExportCleanup] ++ session_children() ++ consumer_children() ++ [Endpoint]

    Supervisor.start_link(children,
      strategy: :one_for_one,
      name: SonimbusReports.Supervisor
    )
  end

  defp session_children do
    case Application.get_env(:sonimbus_reports, AuthSession) do
      nil -> []
      config -> [{JWKS, name: AuthSession, fetcher: Keyword.fetch!(config, :jwks_fetcher)}]
    end
  end

  defp consumer_children do
    case Application.get_env(:sonimbus_reports, :amqp_url) do
      nil -> []
      url -> [{MessageConsumer, url}]
    end
  end
end
