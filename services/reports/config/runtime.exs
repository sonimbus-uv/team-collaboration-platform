import Config

config :sonimbus_reports, SonimbusReports.Repo,
  username: System.get_env("REPORTS_DB_USER", "reports_service"),
  password: System.fetch_env!("REPORTS_DB_PASSWORD"),
  hostname: System.get_env("REPORTS_DB_HOST", "localhost"),
  port: String.to_integer(System.get_env("REPORTS_DB_PORT", "5432")),
  database:
    if(config_env() == :test,
      do: System.get_env("REPORTS_TEST_DB_NAME", "sonimbus_reports_test"),
      else: System.get_env("REPORTS_DB_NAME", "team_collaboration")
    ),
  parameters: [search_path: "reports,public"]

config :sonimbus_reports, :time_zone, System.get_env("REPORTS_TIME_ZONE", "America/Mexico_City")

config :sonimbus_reports, SonimbusReports.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: String.to_integer(System.get_env("REPORTS_HTTP_PORT", "3004"))]
