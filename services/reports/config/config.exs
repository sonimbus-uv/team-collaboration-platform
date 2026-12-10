import Config

config :sonimbus_reports, ecto_repos: [SonimbusReports.Repo]
config :elixir, :time_zone_database, Tzdata.TimeZoneDatabase
config :tzdata, :autoupdate, :disabled
config :phoenix, :json_library, Jason

config :logger, :default_formatter, metadata: [:request_id, :operation, :error_type]

config :sonimbus_reports, SonimbusReports.Endpoint,
  adapter: Bandit.PhoenixAdapter,
  render_errors: [formats: [json: SonimbusReports.ErrorJSON], layout: false]

if config_env() == :test do
  config :sonimbus_reports, SonimbusReports.Repo,
    pool: Ecto.Adapters.SQL.Sandbox,
    pool_size: 8
end
