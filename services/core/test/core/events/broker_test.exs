defmodule Core.Events.BrokerTest do
  use Core.DataCase, async: false

  @moduletag :broker

  alias Core.Events.{Consumer, Inject}
  alias Core.{Profiles, Sessions}

  defp eventually(fun, attempts \\ 50) do
    cond do
      fun.() -> true
      attempts == 0 -> false
      true -> Process.sleep(100) && eventually(fun, attempts - 1)
    end
  end

  defp publish(routing_key, body) do
    {:ok, connection} = AMQP.Connection.open(System.fetch_env!("CORE_TEST_AMQP_PUBLISH_URL"))
    {:ok, channel} = AMQP.Channel.open(connection)
    :ok = AMQP.Basic.publish(channel, "sonimbus.events", routing_key, body, persistent: true)
    AMQP.Connection.close(connection)
  end

  defp dead_lettered?(queue) do
    {:ok, connection} = AMQP.Connection.open(System.fetch_env!("CORE_TEST_AMQP_ADMIN_URL"))
    {:ok, channel} = AMQP.Channel.open(connection)

    result =
      eventually(fn ->
        match?({:ok, _body, _meta}, AMQP.Basic.get(channel, queue, no_ack: true))
      end)

    AMQP.Connection.close(connection)
    result
  end

  defp start_consumer(queue, name) do
    start_supervised!(
      {Consumer,
       name: name,
       producer:
         {BroadwayRabbitMQ.Producer,
          queue: queue,
          connection: System.fetch_env!("CORE_AMQP_URL"),
          qos: [prefetch_count: 10],
          on_failure: :reject_and_requeue_once}}
    )
  end

  test "session.revoked published by Auth reaches Core through RabbitMQ" do
    start_consumer("core.session-revoked.v1", :broker_session_consumer)
    sid = Ecto.UUID.generate()
    {:ok, envelope} = Inject.build("session.revoked", sid: sid)

    publish("session.revoked", Jason.encode!(envelope))

    assert eventually(fn -> Sessions.revoked?(sid) end)
  end

  test "user.updated published by Auth updates the local profile once" do
    start_consumer("core.user-updated.v1", :broker_user_consumer)
    user = Ecto.UUID.generate()

    {:ok, envelope} =
      Inject.build("user.updated", user_id: user, display_name: "Por AMQP", version: 1)

    payload = Jason.encode!(envelope)

    publish("user.updated", payload)
    publish("user.updated", payload)

    assert eventually(fn -> match?(%{display_name: "Por AMQP"}, Profiles.get_profile(user)) end)
  end

  test "an invalid message ends in the dead-letter queue" do
    start_consumer("core.session-revoked.v1", :broker_dead_letter_consumer)

    publish("session.revoked", "not json")

    assert dead_lettered?("core.session-revoked.v1.dlq")
  end
end
