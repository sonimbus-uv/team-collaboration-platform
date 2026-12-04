defmodule Core.EventsTest do
  use Core.DataCase, async: true

  import Core.Fixtures

  alias Core.{Events, Profiles, Sessions}
  alias Core.Events.{Inject, ProcessedEvent}
  alias Core.Profiles.UserProfile

  defp body(type, opts) do
    {:ok, envelope} = Inject.build(type, opts)
    Jason.encode!(envelope)
  end

  defp processed?(event_id),
    do: Repo.exists?(from p in ProcessedEvent, where: p.event_id == ^event_id)

  describe "session.revoked" do
    test "installs a tombstone and records the event" do
      sid = Ecto.UUID.generate()
      event_id = Ecto.UUID.generate()

      assert {:ok, :applied} =
               Events.apply_body(body("session.revoked", sid: sid, event_id: event_id))

      assert Sessions.revoked?(sid)
      assert processed?(event_id)
    end

    test "a duplicate delivery is not applied twice" do
      sid = Ecto.UUID.generate()
      event_id = Ecto.UUID.generate()
      payload = body("session.revoked", sid: sid, event_id: event_id)

      assert {:ok, :applied} = Events.apply_body(payload)
      assert {:ok, :duplicate} = Events.apply_body(payload)

      assert Repo.aggregate(from(p in ProcessedEvent, where: p.event_id == ^event_id), :count) ==
               1
    end

    test "rejects an unknown reason and leaves no trace" do
      sid = Ecto.UUID.generate()
      event_id = Ecto.UUID.generate()

      assert {:error, :invalid_payload} =
               Events.apply_body(
                 body("session.revoked", sid: sid, event_id: event_id, reason: "because")
               )

      refute Sessions.revoked?(sid)
      refute processed?(event_id)
    end
  end

  describe "user.updated" do
    test "creates the profile for an unknown user" do
      user = user_id()

      assert {:ok, :applied} =
               Events.apply_body(
                 body("user.updated", user_id: user, display_name: "Ana López", version: 1)
               )

      assert %UserProfile{display_name: "Ana López", version: 1, account_status: :active} =
               Profiles.get_profile(user)
    end

    test "the first event replaces the name declared by the client (D-29)" do
      user = user_id()
      {:ok, _} = Profiles.put_display_name(user, %{"display_name" => "Declarado"})

      assert {:ok, :applied} =
               Events.apply_body(
                 body("user.updated", user_id: user, display_name: "De Auth", version: 1)
               )

      assert %UserProfile{display_name: "De Auth", version: 1} = Profiles.get_profile(user)

      assert {:error, :managed_by_auth} =
               Profiles.put_display_name(user, %{"display_name" => "X"})
    end

    test "only a greater version replaces the profile" do
      user = user_id()

      for {name, version} <- [{"Dos", 2}, {"Uno", 1}, {"Otro dos", 2}, {"Tres", 3}] do
        assert {:ok, :applied} =
                 Events.apply_body(
                   body("user.updated", user_id: user, display_name: name, version: version)
                 )
      end

      assert %UserProfile{display_name: "Tres", version: 3} = Profiles.get_profile(user)
    end

    test "an older version is acknowledged without changing the profile" do
      user = user_id()
      {:ok, :applied} = Events.apply_body(body("user.updated", user_id: user, version: 5))

      assert {:ok, :applied} =
               Events.apply_body(
                 body("user.updated", user_id: user, display_name: "Viejo", version: 4)
               )

      assert %UserProfile{display_name: "Injected user", version: 5} = Profiles.get_profile(user)
    end

    test "a duplicate delivery is not applied twice" do
      user = user_id()
      event_id = Ecto.UUID.generate()

      first =
        body("user.updated", user_id: user, event_id: event_id, display_name: "Uno", version: 1)

      same_id =
        body("user.updated", user_id: user, event_id: event_id, display_name: "Dos", version: 2)

      assert {:ok, :applied} = Events.apply_body(first)
      assert {:ok, :duplicate} = Events.apply_body(same_id)
      assert %UserProfile{display_name: "Uno", version: 1} = Profiles.get_profile(user)
    end

    test "tracks the account status and the avatar" do
      user = user_id()

      assert {:ok, :applied} =
               Events.apply_body(
                 body("user.updated",
                   user_id: user,
                   status: "suspended",
                   avatar_id: "avatar-1",
                   version: 1
                 )
               )

      assert %UserProfile{account_status: :suspended, avatar_id: "avatar-1"} =
               Profiles.get_profile(user)
    end

    test "rejects a display name outside 1-100 characters" do
      event_id = Ecto.UUID.generate()

      assert {:error, :invalid_payload} =
               Events.apply_body(
                 body("user.updated",
                   event_id: event_id,
                   display_name: String.duplicate("a", 101)
                 )
               )

      refute processed?(event_id)
    end

    test "rejects a version below 1" do
      assert {:error, :invalid_payload} = Events.apply_body(body("user.updated", version: 0))
    end
  end

  describe "envelope validation" do
    test "rejects an unknown type" do
      payload =
        Jason.encode!(%{
          "type" => "group.deleted",
          "version" => 1,
          "event_id" => Ecto.UUID.generate(),
          "occurred_at" => DateTime.to_iso8601(DateTime.utc_now()),
          "payload" => %{}
        })

      assert {:error, :unknown_type} = Events.apply_body(payload)
    end

    test "rejects an unsupported version" do
      {:ok, envelope} = Inject.build("user.updated", [])

      assert {:error, :invalid_envelope} =
               Events.apply_body(Jason.encode!(%{envelope | "version" => 2}))
    end

    test "rejects a malformed event_id, invalid JSON and oversized bodies" do
      {:ok, envelope} = Inject.build("user.updated", [])

      assert {:error, :invalid_envelope} =
               Events.apply_body(Jason.encode!(%{envelope | "event_id" => "not-a-uuid"}))

      assert {:error, :invalid_envelope} = Events.apply_body("{")
      assert {:error, :invalid_envelope} = Events.apply_body(String.duplicate("a", 9_000))
    end
  end

  describe "purge_processed/1" do
    test "removes only events older than the retention" do
      old = Ecto.UUID.generate()
      recent = Ecto.UUID.generate()
      now = DateTime.utc_now()

      Repo.insert_all(ProcessedEvent, [
        %{event_id: old, type: "user.updated", processed_at: DateTime.add(now, -31 * 86_400)},
        %{event_id: recent, type: "user.updated", processed_at: DateTime.add(now, -29 * 86_400)}
      ])

      assert Events.purge_processed() >= 1
      refute processed?(old)
      assert processed?(recent)
    end
  end
end
