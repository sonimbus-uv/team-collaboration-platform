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

    children =
      children ++
        project_deadline_children() ++
        channel_access_listener() ++ reports_access_children() ++ reports_publisher_children()

    Supervisor.start_link(children, opts)
  end

  defp project_deadline_children do
    case Application.get_env(:core, Core.Projects.DeadlineWorker) do
      nil -> []
      options -> [{Core.Projects.DeadlineWorker, options}]
    end
  end

  defp channel_access_listener do
    case Application.get_env(:core, CoreWeb.ChannelAccessRouter) do
      nil ->
        []

      config ->
        [
          Supervisor.child_spec(
            {Bandit,
             scheme: :https,
             plug: CoreWeb.ChannelAccessRouter,
             ip: config.ip,
             port: config.port,
             certfile: config.certfile,
             keyfile: config.keyfile},
            id: CoreWeb.ChannelAccessRouter
          )
        ]
    end
  end

  defp reports_access_children do
    case Application.get_env(:core, CoreWeb.ReportsAccess) do
      nil ->
        []

      config ->
        listener = {Bandit, Keyword.fetch!(config, :listener)}
        [Supervisor.child_spec(listener, id: CoreWeb.ReportsAccess)]
    end
  end

  defp reports_publisher_children do
    if Application.get_env(:core, Core.Messaging.ReportsPublisher) do
      [Core.Messaging.ReportsPublisher]
    else
      []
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
