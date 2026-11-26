import Config

config :sonimbus_files, SonimbusFiles.Repo,
  username: System.get_env("FILES_DB_USER", "files_service"),
  password: System.fetch_env!("FILES_DB_PASSWORD"),
  hostname: System.get_env("FILES_DB_HOST", "localhost"),
  port: String.to_integer(System.get_env("FILES_DB_PORT", "5432")),
  database: System.get_env("FILES_DB_NAME", "team_collaboration")

config :sonimbus_files, SonimbusFiles.Storage,
  endpoint: System.get_env("FILES_S3_ENDPOINT", "http://localhost:9000"),
  bucket: System.get_env("MINIO_BUCKET", "sonimbus-files"),
  region: System.get_env("FILES_S3_REGION", "us-east-1")

default_http_port = if config_env() == :test, do: "0", else: "3003"

config :sonimbus_files, SonimbusFiles.Http.Router,
  port: String.to_integer(System.get_env("FILES_HTTP_PORT", default_http_port)),
  ip: System.get_env("FILES_HTTP_IP", "127.0.0.1")

config :sonimbus_files, SonimbusFiles.Auth.AccessToken,
  issuer: System.get_env("FILES_JWT_ISSUER"),
  jwks_url: System.get_env("FILES_JWKS_URL")

config :sonimbus_files, SonimbusFiles.Auth.SessionCheck,
  url: System.get_env("FILES_AUTH_SESSION_CHECK_URL"),
  service_token_file: System.get_env("FILES_AUTH_SERVICE_TOKEN_FILE"),
  ca_file: System.get_env("FILES_AUTH_CA_FILE")
