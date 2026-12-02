defmodule Core.ConcurrencyCase do
  @moduledoc false
  use ExUnit.CaseTemplate

  alias Core.Repo
  alias Ecto.Adapters.SQL.Sandbox

  @table :core_concurrency_groups

  using do
    quote do
      import Core.Fixtures
      import Core.ConcurrencyCase, only: [race: 1, track: 1]

      alias Core.Repo

      @moduletag :concurrency
      @endpoint CoreWeb.Endpoint
    end
  end

  setup_all do
    if :ets.whereis(@table) == :undefined do
      :ets.new(@table, [:named_table, :public])
    end

    :ok
  end

  setup do
    Sandbox.mode(Repo, :auto)

    on_exit(fn ->
      Sandbox.mode(Repo, :auto)
      for {group_id} <- :ets.tab2list(@table), do: cleanup_group(group_id)
      :ets.delete_all_objects(@table)
      Sandbox.mode(Repo, :manual)
    end)

    :ok
  end

  def track(group) do
    :ets.insert(@table, {group.id})
    group
  end

  def race(funs) do
    tasks =
      for fun <- funs do
        Task.async(fn ->
          receive do
            :go -> fun.()
          end
        end)
      end

    Enum.each(tasks, &send(&1.pid, :go))
    Task.await_many(tasks, 60_000)
  end

  def cleanup_group(group_id) do
    id = Ecto.UUID.dump!(group_id)

    for sql <- [
          "DELETE FROM tasks WHERE project_id IN (SELECT id FROM projects WHERE group_id = $1)",
          "DELETE FROM projects WHERE group_id = $1",
          "DELETE FROM invitations WHERE group_id = $1",
          "DELETE FROM group_bans WHERE group_id = $1",
          "ALTER TABLE moderation_actions DISABLE TRIGGER USER",
          "DELETE FROM moderation_actions WHERE group_id = $1",
          "ALTER TABLE moderation_actions ENABLE TRIGGER USER",
          "DELETE FROM outbox_events WHERE payload->>'group_id' = $1::uuid::text",
          "DELETE FROM channels WHERE group_id = $1",
          "DELETE FROM group_members WHERE group_id = $1",
          "DELETE FROM group_role_permissions WHERE group_id = $1",
          "DELETE FROM groups WHERE id = $1"
        ] do
      if String.contains?(sql, "$1"), do: Repo.query!(sql, [id]), else: Repo.query!(sql)
    end
  end
end
