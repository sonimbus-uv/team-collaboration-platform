import Config

config :sonimbus_files, ecto_repos: [SonimbusFiles.Repo]

config :logger, :default_formatter,
  metadata: [
    :request_id,
    :event_id,
    :attachment_id,
    :dependency,
    :operation,
    :reason,
    :status,
    :exception_type,
    :origin
  ]

config :sonimbus_files, SonimbusFiles.Upload,
  max_file_bytes: 25_000_000,
  multipart_overhead_bytes: 65_536
