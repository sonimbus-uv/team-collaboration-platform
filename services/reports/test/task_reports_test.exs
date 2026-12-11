defmodule SonimbusReports.TaskReportsTest do
  use ExUnit.Case, async: true

  alias Ecto.Adapters.SQL.Sandbox
  alias SonimbusReports.{Messages, Participation, Repo, Tasks}

  @baseline_at "2026-11-20T06:00:00Z"
  @now ~U[2026-11-23 12:00:00Z]

  setup do
    assert :ok = Sandbox.checkout(Repo)
    %{group: Ecto.UUID.generate(), actor: Ecto.UUID.generate()}
  end

  test "calculates active tasks at cutoff with late changes, a baseline and versioned history",
       ctx do
    completed = Ecto.UUID.generate()
    removed = Ecto.UUID.generate()
    updated = Ecto.UUID.generate()

    assert {:ok, :recorded} =
             Tasks.ingest(change(ctx, updated, 3, "deleted", "done", "2026-11-22T06:00:00Z"))

    assert {:ok, :recorded} =
             Tasks.ingest(
               change(ctx, updated, 2, "status_changed", "done", "2026-11-21T10:00:00Z")
             )

    assert {:ok, :recorded} =
             Tasks.ingest(
               change(ctx, removed, 2, "archived", "in_progress", "2026-11-21T11:00:00Z")
             )

    assert {:ok, %{coverage: :none, total: nil}} =
             Tasks.report(ctx.group, period("2026-11-21"), @now)

    snapshot =
      baseline(ctx.group, [
        item(completed, "done"),
        item(removed, "in_progress"),
        item(updated, "pending")
      ])

    assert {:ok, :recorded} = Tasks.ingest(snapshot)
    assert {:ok, :duplicate} = Tasks.ingest(snapshot)

    assert {:ok,
            %{
              coverage: :full,
              total: 2,
              statuses: %{"done" => 2, "in_progress" => 0, "pending" => 0}
            }} =
             Tasks.report(ctx.group, period("2026-11-21"), @now)

    assert {:ok, %{total: 1, statuses: %{"done" => 1}}} =
             Tasks.report(ctx.group, period("2026-11-22"), @now)

    assert {:ok, :recorded} =
             Tasks.ingest(change(ctx, updated, 4, "restored", "done", "2026-11-23T08:00:00Z"))

    assert {:ok, %{total: 1, statuses: %{"done" => 1}}} =
             Tasks.report(ctx.group, period("2026-11-22"), @now)

    assert {:ok, %{total: 2, statuses: %{"done" => 2}}} =
             Tasks.report(ctx.group, period("2026-11-23"), @now)

    assert {:ok, %{coverage: :none, statuses: nil}} =
             Tasks.report(ctx.group, period("2026-11-24"), @now)
  end

  test "participation counts historical actors, excludes archive operations and reports missing authors",
       ctx do
    assert :ok = Messages.start_collection(~U[2026-11-20 06:00:00Z])

    assert {:ok, %{coverage: :none, totals: nil}} =
             Participation.report(ctx.group, period("2026-11-21"), @now)

    assert {:ok, :recorded} = Tasks.ingest(baseline(ctx.group, []))

    task = Ecto.UUID.generate()

    assert {:ok, :recorded} =
             Tasks.ingest(change(ctx, task, 1, "created", "pending", "2026-11-21T09:00:00Z"))

    transition = change(ctx, task, 2, "status_changed", "done", "2026-11-21T10:00:00Z")
    assert {:ok, :recorded} = Tasks.ingest(transition)
    assert {:ok, :duplicate} = Tasks.ingest(transition)

    assert {:ok, :recorded} =
             Tasks.ingest(change(ctx, task, 3, "archived", "done", "2026-11-21T11:00:00Z"))

    assert {:ok, :recorded} = Messages.ingest(message(ctx.group, %{"author_id" => ctx.actor}))
    assert {:ok, :recorded} = Messages.ingest(message(ctx.group, %{}))

    assert {:ok, :recorded} =
             Messages.ingest(message(Ecto.UUID.generate(), %{"author_id" => ctx.actor}))

    assert {:ok,
            %{
              coverage: :full,
              members: [%{user_id: actor, messages: 1, tasks_created: 1, task_status_changes: 1}],
              totals: %{messages: 2, tasks_created: 1, task_status_changes: 1},
              unattributed_messages: 1
            }} = Participation.report(ctx.group, period("2026-11-21"), @now)

    assert actor == ctx.actor
  end

  defp period(date) do
    {:ok, period} = Messages.validate_period(date, date)
    period
  end

  defp baseline(group, tasks) do
    envelope("task.reporting_baseline", %{
      "group_id" => group,
      "observed_at" => @baseline_at,
      "tasks" => tasks
    })
  end

  defp item(task_id, status), do: %{"task_id" => task_id, "task_version" => 1, "status" => status}

  defp change(ctx, task, version, operation, status, time) do
    envelope("task.reporting_updated", %{
      "group_id" => ctx.group,
      "actor_id" => ctx.actor,
      "task_id" => task,
      "task_version" => version,
      "operation" => operation,
      "status" => status,
      "occurred_at" => time
    })
  end

  defp message(group, payload) do
    envelope(
      "message.created",
      Map.merge(payload, %{
        "group_id" => group,
        "message_id" => Ecto.UUID.generate(),
        "occurred_at" => "2026-11-21T12:00:00Z"
      })
    )
  end

  defp envelope(type, payload) do
    %{"type" => type, "version" => 1, "event_id" => Ecto.UUID.generate(), "payload" => payload}
  end
end
