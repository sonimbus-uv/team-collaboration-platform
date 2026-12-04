defmodule Core.OutboxTest do
  use Core.DataCase, async: true

  import Core.Fixtures

  alias Core.{Community, Outbox, Tasks}
  alias Core.Outbox.Event

  setup do
    Repo.delete_all(Event)
    :ok
  end

  defp events(type),
    do: Repo.all(from e in Event, where: e.type == ^type, order_by: e.occurred_at)

  describe "enqueue/3" do
    test "stores a pending event with the envelope fields" do
      correlation_id = Ecto.UUID.generate()

      assert {:ok, event} =
               Outbox.enqueue("member.joined", %{group_id: Ecto.UUID.generate()},
                 correlation_id: correlation_id
               )

      stored = Repo.get!(Event, event.event_id)
      assert stored.type == "member.joined"
      assert stored.version == 1
      assert stored.correlation_id == correlation_id
      assert stored.published_at == nil
      assert %DateTime{} = stored.occurred_at
    end

    test "is rolled back together with the surrounding transaction" do
      result =
        Repo.transact(fn ->
          {:ok, _event} = Outbox.enqueue("task.updated", %{id: Ecto.UUID.generate()})
          {:error, :domain_change_failed}
        end)

      assert result == {:error, :domain_change_failed}
      assert events("task.updated") == []
    end
  end

  describe "pending/1 and mark_published/2" do
    test "keeps the same event_id across reads and publish retries" do
      {:ok, event} = Outbox.enqueue("member.joined", %{n: 1})

      [first] = Outbox.pending()
      [second] = Outbox.pending()

      assert first.event_id == event.event_id
      assert second.event_id == event.event_id
      assert Outbox.envelope(first).event_id == Outbox.envelope(second).event_id
    end

    test "lists pending events oldest first and honors the limit" do
      {:ok, a} = Outbox.enqueue("member.joined", %{n: 1})
      {:ok, b} = Outbox.enqueue("member.joined", %{n: 2})
      {:ok, _c} = Outbox.enqueue("member.joined", %{n: 3})

      assert [first, second] = Outbox.pending(2)
      assert [first.event_id, second.event_id] == [a.event_id, b.event_id]
    end

    test "marks an event as published once" do
      {:ok, event} = Outbox.enqueue("member.joined", %{n: 1})

      assert :ok = Outbox.mark_published(event.event_id)
      assert {:error, :not_pending} = Outbox.mark_published(event.event_id)
      assert Outbox.pending() == []
      assert %DateTime{} = Repo.get!(Event, event.event_id).published_at
    end
  end

  describe "publisher" do
    test "is disabled by default and leaves events pending" do
      refute Outbox.publisher_enabled?()

      {:ok, event} = Outbox.enqueue("member.joined", %{n: 1})

      assert [%Event{event_id: id, published_at: nil}] = Outbox.pending()
      assert id == event.event_id
    end
  end

  describe "member.joined" do
    setup do
      owner = user_id()
      %{owner: owner, group: group_fixture(owner)}
    end

    test "is written with the membership", %{owner: owner, group: group} do
      invitation = invitation_fixture(group, owner, %{"max_uses" => 2})
      user = user_id()

      assert {:ok, :joined, _group, :member} = Community.join_group(invitation.code, user)

      assert [event] = events("member.joined")
      assert event.version == 1
      assert event.payload["group_id"] == group.id
      assert event.payload["user_id"] == user
      assert event.payload["role"] == "member"
      assert {:ok, _, _} = DateTime.from_iso8601(event.payload["joined_at"])
    end

    test "is not written for an existing member", %{owner: owner, group: group} do
      invitation = invitation_fixture(group, owner, %{"max_uses" => 2})

      assert {:ok, :already_member, _group, :admin} = Community.join_group(invitation.code, owner)
      assert events("member.joined") == []
    end

    test "is not written when the invitation is exhausted", %{owner: owner, group: group} do
      invitation = invitation_fixture(group, owner, %{"max_uses" => 1})

      assert {:ok, :joined, _, _} = Community.join_group(invitation.code, user_id())
      assert {:error, :invalid_invitation} = Community.join_group(invitation.code, user_id())
      assert [_only_one] = events("member.joined")
    end
  end

  describe "task.updated" do
    setup do
      owner = user_id()
      group = group_fixture(owner)
      project = project_fixture(group, owner)
      %{owner: owner, group: group, task: task_fixture(project, owner)}
    end

    test "is written with the versioned change", %{owner: owner, group: group, task: task} do
      assert {:ok, updated} =
               Tasks.update_task(task.id, owner, %{"version" => task.version, "title" => "Nueva"})

      assert [event] = events("task.updated")
      assert event.payload["id"] == task.id
      assert event.payload["group_id"] == group.id
      assert event.payload["title"] == "Nueva"
      assert event.payload["version"] == updated.version
    end

    test "is not written on a version conflict", %{owner: owner, task: task} do
      assert {:ok, _} =
               Tasks.update_task(task.id, owner, %{"version" => task.version, "title" => "Uno"})

      assert {:error, {:version_conflict, _current}} =
               Tasks.update_task(task.id, owner, %{"version" => task.version, "title" => "Dos"})

      assert [_only_one] = events("task.updated")
    end

    test "is not written when nothing changes", %{owner: owner, task: task} do
      assert {:ok, _} =
               Tasks.update_task(task.id, owner, %{
                 "version" => task.version,
                 "title" => task.title
               })

      assert events("task.updated") == []
    end
  end
end
