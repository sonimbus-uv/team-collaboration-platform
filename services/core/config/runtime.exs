import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/core start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :core, CoreWeb.Endpoint, server: true
end

# Core usa la serie 3000 de los servicios internos (Auth en 3001).
config :core, CoreWeb.Endpoint, http: [port: String.to_integer(System.get_env("PORT", "3002"))]

projects_time_zone = System.get_env("REPORTS_TIME_ZONE", "America/Mexico_City")
config :core, :projects_time_zone, projects_time_zone

if config_env() != :test do
  config :core, Core.Projects.DeadlineWorker, time_zone: projects_time_zone
end

if config_env() in [:dev, :test] do
  # Usuario y esquema propios de Core (D-13, database/postgres/). La contraseña
  # es CORE_DB_PASSWORD de infrastructure/.env; ver services/core/.env.example.
  config :core, Core.Repo,
    username: System.get_env("CORE_DB_USER", "core_service"),
    password:
      System.get_env("CORE_DB_PASSWORD") ||
        raise("falta la variable de entorno CORE_DB_PASSWORD; ver services/core/.env.example"),
    hostname: System.get_env("CORE_DB_HOST", "localhost"),
    port: String.to_integer(System.get_env("CORE_DB_PORT", "5432")),
    database: System.get_env("CORE_DB_NAME", "team_collaboration")
end

# Orígenes permitidos en el WebSocket (/socket), separados por comas, con el
# formato de check_origin de Phoenix ("https://app.example", "//localhost").
# Los clientes nativos (JavaFX y Flutter) no envían Origin y siempre pasan;
# la lista solo filtra navegadores. Sin la variable: en desarrollo, localhost
# con cualquier esquema y puerto; en producción, el host de PHX_HOST.
if config_env() in [:dev, :prod] do
  ws_origins =
    case {System.get_env("CORE_WS_ALLOWED_ORIGINS"), config_env()} do
      {nil, :dev} -> ["//localhost", "//127.0.0.1"]
      {nil, :prod} -> true
      {value, _env} -> value |> String.split(",", trim: true) |> Enum.map(&String.trim/1)
    end

  config :core, CoreWeb.Endpoint, check_origin: ws_origins
end

if config_env() != :test and System.get_env("CORE_REPORTS_INTERNAL_IP") do
  {:ok, ip} =
    :inet.parse_ipv4_address(String.to_charlist(System.fetch_env!("CORE_REPORTS_INTERNAL_IP")))

  {:ok, gateway_ip} =
    "CORE_REPORTS_GATEWAY_IP"
    |> System.fetch_env!()
    |> String.to_charlist()
    |> :inet.parse_ipv4_address()

  {:ok, <<_::256>> = credential_digest} =
    "CORE_REPORTS_TOKEN_HASH_FILE"
    |> System.fetch_env!()
    |> File.read!()
    |> String.trim()
    |> Base.decode16(case: :mixed)

  config :core, CoreWeb.ReportsAccess,
    credential_digest: credential_digest,
    gateway_ip: gateway_ip,
    listener: [
      plug: CoreWeb.ReportsAccess,
      scheme: :https,
      ip: ip,
      port: String.to_integer(System.get_env("CORE_REPORTS_INTERNAL_PORT", "3442")),
      certfile: System.fetch_env!("CORE_REPORTS_INTERNAL_CERT_FILE"),
      keyfile: System.fetch_env!("CORE_REPORTS_INTERNAL_KEY_FILE")
    ]
end

# ScyllaDB (D-05): nodos como "host:puerto", separados por comas.
config :core, Core.Scylla,
  nodes: System.get_env("CORE_SCYLLA_NODES", "localhost:9042") |> String.split(",", trim: true),
  keyspace: System.get_env("CORE_SCYLLA_KEYSPACE", "sonimbus_core")

if config_env() != :test and System.get_env("CORE_REPORTS_AMQP_URL") not in [nil, ""] do
  config :core, Core.Messaging.ReportsPublisher, System.fetch_env!("CORE_REPORTS_AMQP_URL")
end

if System.get_env("CORE_CONSUMERS_ENABLED") == "true" do
  config :core, Core.Events,
    consumers: true,
    amqp_url:
      System.get_env("CORE_AMQP_URL") ||
        raise("falta CORE_AMQP_URL para activar los consumidores de eventos")
end

config :core, Core.Profiles, auth_managed: System.get_env("CORE_PROFILE_AUTH_MANAGED") == "true"

if url = System.get_env("CORE_SESSION_CHECK_URL") do
  uri = URI.parse(url)

  unless uri.scheme == "https" and is_binary(uri.host) and uri.userinfo == nil and
           uri.path == "/internal/v1/sessions/check" and uri.query == nil and uri.fragment == nil do
    raise "CORE_SESSION_CHECK_URL debe apuntar a la API interna HTTPS de Auth"
  end

  credential =
    (System.get_env("CORE_SESSION_CHECK_TOKEN_FILE") ||
       raise("falta CORE_SESSION_CHECK_TOKEN_FILE"))
    |> File.read!()
    |> String.trim()

  unless Regex.match?(~r/\Asvc_[A-Za-z0-9_-]{43}\z/, credential) do
    raise "credencial no válida en CORE_SESSION_CHECK_TOKEN_FILE"
  end

  config :core, Core.Sessions.Authority, %{
    url: url,
    credential: credential,
    ca_file: System.get_env("CORE_JWKS_CA_FILE")
  }
end

if files_origin = System.get_env("CORE_FILES_ATTACHMENT_URL") do
  origin = URI.parse(files_origin)

  unless match?(
           %URI{scheme: "https", host: host, userinfo: nil, query: nil, fragment: nil}
           when is_binary(host),
           origin
         ) and origin.path in [nil, "", "/"] do
    raise "CORE_FILES_ATTACHMENT_URL must be an HTTPS origin"
  end

  credential =
    "CORE_FILES_ATTACHMENT_TOKEN_FILE" |> System.fetch_env!() |> File.read!() |> String.trim()

  case credential do
    "svc_" <> encoded ->
      unless match?({:ok, <<_::256>>}, Base.url_decode64(encoded, padding: false)),
        do: raise("Invalid Files attachment credential")

    _invalid ->
      raise "Invalid Files attachment credential"
  end

  config :core, Core.Messaging.AttachmentAuthority, %{
    origin: origin,
    credential: credential,
    ca_file: System.fetch_env!("CORE_FILES_ATTACHMENT_CA_FILE")
  }
end

if address = System.get_env("CORE_FILES_CHECK_IP") do
  {:ok, ip} = :inet.parse_ipv4_address(String.to_charlist(address))

  {:ok, gateway_ip} =
    "CORE_FILES_CHECK_GATEWAY_IP"
    |> System.fetch_env!()
    |> String.to_charlist()
    |> :inet.parse_ipv4_address()

  {:ok, <<_::256>> = token_digest} =
    "CORE_FILES_TOKEN_HASH_FILE"
    |> System.fetch_env!()
    |> File.read!()
    |> String.trim()
    |> Base.decode16(case: :mixed)

  config :core, CoreWeb.ChannelAccessRouter, %{
    ip: ip,
    gateway_ip: gateway_ip,
    port: String.to_integer(System.get_env("CORE_FILES_CHECK_PORT", "3444")),
    certfile: System.fetch_env!("CORE_FILES_CHECK_CERT_PATH"),
    keyfile: System.fetch_env!("CORE_FILES_CHECK_KEY_PATH"),
    token_digest: token_digest
  }
end

livekit_api_key = System.get_env("LIVEKIT_API_KEY")
livekit_api_secret = System.get_env("LIVEKIT_API_SECRET")
livekit_url = System.get_env("LIVEKIT_URL")

if (config_env() != :test and livekit_api_key) && livekit_api_secret && livekit_url do
  config :core, Core.Voice,
    api_key: livekit_api_key,
    api_secret: livekit_api_secret,
    url: livekit_url
end

# Verificación del access JWT de Auth (contracts/token-profile.md). El issuer
# debe ser igual a AUTH_JWT_ISSUER de Auth; las pruebas usan config/test.exs.
if config_env() in [:dev, :prod] do
  {default_issuer, default_jwks_url} =
    if config_env() == :dev,
      do: {"https://auth.example.invalid", "https://localhost:8443/.well-known/jwks.json"},
      else: {nil, nil}

  jwt_issuer =
    System.get_env("CORE_JWT_ISSUER", default_issuer) ||
      raise "falta la variable de entorno CORE_JWT_ISSUER"

  jwks_url =
    System.get_env("CORE_JWKS_URL", default_jwks_url) ||
      raise "falta la variable de entorno CORE_JWKS_URL"

  config :core, Core.AccessToken,
    issuer: jwt_issuer,
    jwks_fetcher: {Core.AccessToken.HTTPFetcher, :fetch, [jwks_url]}
end

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :core, Core.Repo,
    # ssl: true,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    # For machines with several cores, consider starting multiple pools of `pool_size`
    # pool_count: 4,
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"

  config :core, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :core, CoreWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://bandit.hexdocs.pm/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :core, CoreWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :core, CoreWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.
end
