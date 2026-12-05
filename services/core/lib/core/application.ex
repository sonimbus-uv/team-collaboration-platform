defmodule Core.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      CoreWeb.Telemetry,
      Core.Repo,
      Core.Authorization.Cache,
      {DNSCluster, query: Application.get_env(:core, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Core.PubSub},
      CoreWeb.Presence,
      Core.AccessToken.JWKS,
      Core.Scylla,
      Core.Sessions,
      {Task.Supervisor, name: Core.TaskSupervisor},
      Core.Events.Supervisor,
      # Start to serve requests, typically the last entry
      CoreWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Core.Supervisor]
    Supervisor.start_link(children ++ channel_access_listener(), opts)
  end

  defp channel_access_listener do
    case Application.get_env(:core, CoreWeb.ChannelAccessRouter) do
      nil ->
        []

      config ->
        [
          {Bandit,
           scheme: :https,
           plug: CoreWeb.ChannelAccessRouter,
           ip: config.ip,
           port: config.port,
           certfile: config.certfile,
           keyfile: config.keyfile}
        ]
    end
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    CoreWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
