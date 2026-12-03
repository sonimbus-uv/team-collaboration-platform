defmodule Core.Events.ConsumerTest do
  use Core.DataCase, async: false

  alias Core.Events.{Consumer, Inject, ProcessedEvent}
  alias Core.{Profiles, Sessions}

  setup do
    name = :"consumer_#{System.unique_integer([:positive])}"
    start_supervised!({Consumer, name: name, producer: {Broadway.DummyProducer, []}})
    %{name: name}
  end

  defp body(type, opts) do
    {:ok, envelope} = Inject.build(type, opts)
    Jason.encode!(envelope)
  end

  test "acknowledges and applies a valid session.revoked", %{name: name} do
    sid = Ecto.UUID.generate()
    payload = body("session.revoked", sid: sid)

    ref = Broadway.test_message(name, payload)

    assert_receive {:ack, ^ref, [%{data: ^payload}], []}
    assert Sessions.revoked?(sid)
  end

  test "acknowledges a duplicate delivery without applying it again", %{name: name} do
    user = Ecto.UUID.generate()
    event_id = Ecto.UUID.generate()

    first =
      body("user.updated", user_id: user, event_id: event_id, display_name: "Uno", version: 1)

    again =
      body("user.updated", user_id: user, event_id: event_id, display_name: "Dos", version: 2)

    ref = Broadway.test_message(name, first)
    assert_receive {:ack, ^ref, [_], []}

    ref = Broadway.test_message(name, again)
    assert_receive {:ack, ^ref, [_], []}

    assert %{display_name: "Uno", version: 1} = Profiles.get_profile(user)
    assert Repo.aggregate(from(p in ProcessedEvent, where: p.event_id == ^event_id), :count) == 1
  end

  test "fails an invalid message so the broker dead-letters it", %{name: name} do
    ref = Broadway.test_message(name, "not json")

    assert_receive {:ack, ^ref, [], [%{status: {:failed, :invalid_envelope}}]}
  end

  test "fails an event with an invalid payload without recording it", %{name: name} do
    event_id = Ecto.UUID.generate()
    ref = Broadway.test_message(name, body("session.revoked", event_id: event_id, reason: "nope"))

    assert_receive {:ack, ^ref, [], [%{status: {:failed, :invalid_payload}}]}
    refute Repo.exists?(from p in ProcessedEvent, where: p.event_id == ^event_id)
  end
end
