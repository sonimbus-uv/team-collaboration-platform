import Config

if url = System.get_env("FILES_AMQP_URL") do
  unless match?(
           %URI{scheme: scheme, host: host} when scheme in ["amqp", "amqps"] and is_binary(host),
           URI.parse(url)
         ) do
    raise "FILES_AMQP_URL must identify an AMQP broker"
  end

  config :sonimbus_files, SonimbusFiles.Events.RevocationConsumer, url: url
end

config :sonimbus_files, SonimbusFiles.Persistence.Repo,
  log: false,
  username: System.get_env("FILES_DB_USER", "files_service"),
  password: System.fetch_env!("FILES_DB_PASSWORD"),
  hostname: System.get_env("FILES_DB_HOST", "localhost"),
  port: String.to_integer(System.get_env("FILES_DB_PORT", "5432")),
  database: System.get_env("FILES_DB_NAME", "team_collaboration")

config :sonimbus_files, SonimbusFiles.Integrations.Storage,
  endpoint: System.get_env("FILES_S3_ENDPOINT", "http://localhost:9000"),
  bucket: System.get_env("MINIO_BUCKET", "sonimbus-files"),
  region: System.get_env("FILES_S3_REGION", "us-east-1")

default_http_port = if config_env() == :test, do: "0", else: "3003"

config :sonimbus_files, SonimbusFiles.Http.Router,
  port: String.to_integer(System.get_env("FILES_HTTP_PORT", default_http_port)),
  ip: System.get_env("FILES_HTTP_IP", "127.0.0.1")

config :sonimbus_files, SonimbusFiles.Auth.AccessToken,
  issuer: System.get_env("FILES_JWT_ISSUER"),
  jwks_url: System.get_env("FILES_JWKS_URL"),
  jwks_ca_file: System.get_env("FILES_JWKS_CA_FILE")

config :sonimbus_files, SonimbusFiles.Auth.SessionCheck,
  url: System.get_env("FILES_AUTH_SESSION_CHECK_URL"),
  service_token_file: System.get_env("FILES_AUTH_SERVICE_TOKEN_FILE"),
  ca_file: System.get_env("FILES_AUTH_CA_FILE")

if url = System.get_env("FILES_CORE_ACCESS_URL") do
  config :sonimbus_files, :channel_permissions, SonimbusFiles.Integrations.CoreChannelAccess

  config :sonimbus_files, SonimbusFiles.Integrations.CoreChannelAccess,
    url: url,
    token_file: System.fetch_env!("FILES_CORE_ACCESS_TOKEN_FILE"),
    ca_file: System.fetch_env!("FILES_CORE_ACCESS_CA_FILE")
end

if address = System.get_env("FILES_ATTACHMENT_IP") do
  {:ok, ip} = :inet.parse_address(String.to_charlist(address))

  {:ok, gateway_ip} =
    "FILES_ATTACHMENT_GATEWAY_IP"
    |> System.fetch_env!()
    |> String.to_charlist()
    |> :inet.parse_address()

  token_digest =
    "FILES_ATTACHMENT_TOKEN_HASH_FILE"
    |> System.fetch_env!()
    |> File.read!()
    |> String.trim()
    |> Base.decode16!(case: :mixed)

  unless byte_size(token_digest) == 32, do: raise("Invalid Files attachment credential digest")

  config :sonimbus_files, SonimbusFiles.Http.AttachmentRouter, %{
    ip: ip,
    gateway_ip: gateway_ip,
    token_digest: token_digest,
    port: String.to_integer(System.get_env("FILES_ATTACHMENT_PORT", "3445")),
    certfile: System.fetch_env!("FILES_ATTACHMENT_CERT_PATH"),
    keyfile: System.fetch_env!("FILES_ATTACHMENT_KEY_PATH")
  }
end
