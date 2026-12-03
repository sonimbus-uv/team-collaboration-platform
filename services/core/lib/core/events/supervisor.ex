defmodule Core.Events.Supervisor do
  use Supervisor

  @queues [
    {"core.session-revoked.v1", :session_revoked_consumer},
    {"core.user-updated.v1", :user_updated_consumer}
  ]

  def start_link(opts) do
    if enabled?(), do: Supervisor.start_link(__MODULE__, opts), else: :ignore
  end

  def enabled? do
    :core |> Application.get_env(Core.Events, []) |> Keyword.get(:consumers, false) == true
  end

  @impl true
  def init(_opts) do
    url = :core |> Application.fetch_env!(Core.Events) |> Keyword.fetch!(:amqp_url)

    consumers =
      for {queue, name} <- @queues do
        Supervisor.child_spec(
          {Core.Events.Consumer, name: name, producer: producer(queue, url)},
          id: name
        )
      end

    Supervisor.init(consumers ++ [Core.Events.Janitor], strategy: :one_for_one)
  end

  defp producer(queue, url) do
    {BroadwayRabbitMQ.Producer,
     queue: queue,
     connection: url,
     qos: [prefetch_count: 10],
     on_failure: :reject_and_requeue_once}
  end
end
