defmodule SonimbusFiles.Application do
  @moduledoc "Starts Files and its configured background workers and HTTP listeners."

  use Application

  @impl true
  def start(_type, _args) do
    children =
      [SonimbusFiles.Persistence.Repo, SonimbusFiles.Workers.PendingUploadCleanup, http_server()] ++
        revocation_workers() ++ attachment_listener()

    Supervisor.start_link(children,
      strategy: :one_for_one,
      name: SonimbusFiles.Supervisor
    )
  end

  defp attachment_listener do
    case Application.get_env(:sonimbus_files, SonimbusFiles.Http.AttachmentRouter) do
      nil ->
        []

      config ->
        listener =
          {Bandit,
           scheme: :https,
           plug: SonimbusFiles.Http.AttachmentRouter,
           ip: config.ip,
           port: config.port,
           certfile: config.certfile,
           keyfile: config.keyfile}

        [Supervisor.child_spec(listener, id: SonimbusFiles.Http.AttachmentRouter)]
    end
  end

  defp revocation_workers do
    case Application.get_env(:sonimbus_files, SonimbusFiles.Events.RevocationConsumer) do
      nil ->
        []

      config ->
        [
          SonimbusFiles.Workers.RevocationCleanup,
          {SonimbusFiles.Events.RevocationConsumer, Keyword.fetch!(config, :url)}
        ]
    end
  end

  defp http_server do
    config = Application.fetch_env!(:sonimbus_files, SonimbusFiles.Http.Router)
    {:ok, ip} = :inet.parse_address(String.to_charlist(Keyword.fetch!(config, :ip)))

    {Bandit, plug: SonimbusFiles.Http.Router, ip: ip, port: Keyword.fetch!(config, :port)}
  end
end
