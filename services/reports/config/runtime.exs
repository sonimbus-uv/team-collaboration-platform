import Config

config :phoenix, :filter_parameters, {:keep, []}

export_secret =
  case System.get_env("REPORTS_EXPORT_SECRET") do
    unset when unset in [nil, ""] -> Base.encode64(:crypto.strong_rand_bytes(32))
    secret -> secret
  end

if byte_size(export_secret) < 32 do
  raise ArgumentError, "REPORTS_EXPORT_SECRET must have at least 32 bytes"
end

config :sonimbus_reports, :export_secret, export_secret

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
  parameters: [search_path: "reports,public"],
  log: false

config :sonimbus_reports, :time_zone, System.get_env("REPORTS_TIME_ZONE", "America/Mexico_City")

if config_env() != :test and System.get_env("REPORTS_AMQP_URL") not in [nil, ""] do
  config :sonimbus_reports, :amqp_url, System.fetch_env!("REPORTS_AMQP_URL")

  config :sonimbus_reports,
         :amqp_managed_topology,
         System.get_env("REPORTS_AMQP_MANAGED_TOPOLOGY") == "true"
end

{:ok, http_ip} =
  :inet.parse_address(String.to_charlist(System.get_env("REPORTS_HTTP_IP", "127.0.0.1")))

config :sonimbus_reports, SonimbusReports.Endpoint,
  http: [ip: http_ip, port: String.to_integer(System.get_env("REPORTS_HTTP_PORT", "3004"))]

if System.get_env("REPORTS_SERVER") == "true" do
  config :sonimbus_reports, SonimbusReports.Endpoint, server: true
end

https_origin = fn variable ->
  url = System.fetch_env!(variable)

  case URI.new(url) do
    {:ok, %URI{scheme: "https", host: host, path: path, userinfo: nil, query: nil, fragment: nil}}
    when is_binary(host) and host != "" and path in [nil, "/"] ->
      String.trim_trailing(url, "/")

    _ ->
      raise ArgumentError, "#{variable} must be an HTTPS origin"
  end
end

if config_env() != :test and System.get_env("REPORTS_AUTH_INTERNAL_URL") do
  auth_session = SonimbusReports.Access.AuthSession
  internal_url = https_origin.("REPORTS_AUTH_INTERNAL_URL")
  jwks_url = System.fetch_env!("REPORTS_AUTH_JWKS_URL")
  cacertfile = System.get_env("REPORTS_AUTH_CA_FILE")

  case URI.new(jwks_url) do
    {:ok, %URI{scheme: "https", host: host, userinfo: nil, fragment: nil}}
    when is_binary(host) and host != "" ->
      :ok

    _ ->
      raise ArgumentError, "REPORTS_AUTH_JWKS_URL must use HTTPS"
  end

  config :sonimbus_reports, :session_checker, auth_session

  config :sonimbus_reports, auth_session,
    url: internal_url,
    issuer: System.fetch_env!("REPORTS_AUTH_JWT_ISSUER"),
    credential_path: System.fetch_env!("REPORTS_AUTH_SERVICE_TOKEN_FILE"),
    cacertfile: cacertfile,
    jwks_fetcher:
      {Sonimbus.AccessTokens.HTTPFetcher, :fetch, [jwks_url, [cacertfile: cacertfile]]}
end

if config_env() != :test and System.get_env("REPORTS_CORE_INTERNAL_URL") do
  permissions = SonimbusReports.Access.CorePermissions

  config :sonimbus_reports, :permissions_checker, permissions

  config :sonimbus_reports, permissions,
    url: https_origin.("REPORTS_CORE_INTERNAL_URL"),
    credential_path: System.fetch_env!("REPORTS_CORE_SERVICE_TOKEN_FILE"),
    cacertfile: System.get_env("REPORTS_CORE_CA_FILE")
end
