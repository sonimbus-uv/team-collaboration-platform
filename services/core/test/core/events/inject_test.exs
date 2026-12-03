defmodule Core.Events.InjectTest do
  use Core.DataCase, async: false

  alias Core.{Events, Profiles, Sessions}
  alias Core.Events.Inject
  alias Mix.Tasks.Core.InjectEvent

  setup do
    previous = Mix.shell()
    Mix.shell(Mix.Shell.Process)
    on_exit(fn -> Mix.shell(previous) end)
    :ok
  end

  describe "build/2" do
    test "builds a session.revoked envelope with the D-25 fields" do
      sid = Ecto.UUID.generate()

      assert {:ok, envelope} = Inject.build("session.revoked", sid: sid, expires_in: 60)
      assert envelope["type"] == "session.revoked"
      assert envelope["version"] == 1
      assert envelope["payload"]["sid"] == sid
      assert {:ok, _} = Ecto.UUID.cast(envelope["event_id"])
      assert {:ok, _, _} = DateTime.from_iso8601(envelope["occurred_at"])
    end

    test "keeps the event_id it is given" do
      event_id = Ecto.UUID.generate()
      assert {:ok, %{"event_id" => ^event_id}} = Inject.build("user.updated", event_id: event_id)
    end

    test "rejects an unknown type" do
      assert {:error, :unknown_type} = Inject.build("group.deleted", [])
    end

    test "produces envelopes that Core accepts" do
      {:ok, envelope} = Inject.build("user.updated", display_name: "Prueba", version: 1)
      assert {:ok, :applied} = Events.apply_body(Jason.encode!(envelope))
    end
  end

  describe "mix core.inject_event" do
    test "injecting session.revoked takes effect and is idempotent" do
      sid = Ecto.UUID.generate()
      event_id = Ecto.UUID.generate()
      args = ["session.revoked", "--sid", sid, "--event-id", event_id]

      InjectEvent.run(args)
      assert_received {:mix_shell, :info, ["applied " <> ^event_id]}
      assert Sessions.revoked?(sid)

      InjectEvent.run(args)
      assert_received {:mix_shell, :info, ["duplicate " <> ^event_id]}
      assert Sessions.revoked?(sid)
    end

    test "injecting user.updated with a lower version leaves the profile alone" do
      user = Ecto.UUID.generate()

      InjectEvent.run([
        "user.updated",
        "--user-id",
        user,
        "--display-name",
        "Nuevo",
        "--version",
        "3"
      ])

      InjectEvent.run([
        "user.updated",
        "--user-id",
        user,
        "--display-name",
        "Viejo",
        "--version",
        "2"
      ])

      assert %{display_name: "Nuevo", version: 3} = Profiles.get_profile(user)
    end

    test "raises on an unknown type or on an invalid payload" do
      assert_raise Mix.Error, ~r/unknown_type/, fn -> InjectEvent.run(["group.deleted"]) end

      assert_raise Mix.Error, ~r/invalid_payload/, fn ->
        InjectEvent.run(["session.revoked", "--reason", "nope"])
      end
    end

    test "prints the usage without arguments" do
      assert_raise Mix.Error, ~r/usage/, fn -> InjectEvent.run([]) end
    end
  end
end
