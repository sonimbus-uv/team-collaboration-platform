defmodule SonimbusReports.Participation do
  @moduledoc "Summarizes historical message and task activity by actor."

  alias SonimbusReports.{Messages, MessageStorage, ReportWindow, TaskStorage}

  def report(group_id, %Date.Range{} = period, now \\ DateTime.utc_now()) do
    zone = Application.fetch_env!(:sonimbus_reports, :time_zone)
    base = %{start_date: period.first, end_date: period.last, time_zone: zone}
    bounds = ReportWindow.bounds(period, zone)

    with {:ok, messages} <- Messages.collection(),
         {:ok, tasks} <- TaskStorage.baseline(group_id) do
      summarize(base, group_id, bounds, now, messages, tasks)
    end
  end

  defp summarize(
         base,
         group_id,
         {first, last},
         now,
         %{started_at: message_start},
         %{observed_at: task_start} = tasks
       ) do
    observed_from = first |> ReportWindow.later(message_start) |> ReportWindow.later(task_start)
    observed_until = ReportWindow.earlier(now, last)

    if DateTime.compare(observed_from, observed_until) == :lt do
      coverage =
        if DateTime.compare(observed_from, first) == :eq and
             DateTime.compare(observed_until, last) == :eq,
           do: :full,
           else: :partial

      with {:ok, messages} <-
             MessageStorage.author_counts(group_id, observed_from, observed_until),
           {:ok, actions} <- TaskStorage.actor_counts(tasks, observed_from, observed_until) do
        observed = %{
          coverage: coverage,
          observed_from: observed_from,
          observed_until: observed_until
        }

        {:ok, base |> Map.merge(observed) |> Map.merge(counts(messages, actions))}
      end
    else
      uncovered(base)
    end
  end

  defp summarize(base, _group_id, _bounds, _now, _messages, _tasks), do: uncovered(base)

  defp uncovered(base) do
    {:ok,
     Map.merge(base, %{
       coverage: :none,
       observed_from: nil,
       observed_until: nil,
       members: [],
       unattributed_messages: nil,
       totals: nil
     })}
  end

  defp counts(messages, actions) do
    {unattributed, messages} = Map.pop(messages, nil, 0)

    members =
      (Map.keys(messages) ++ Enum.map(Map.keys(actions), &elem(&1, 0)))
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.map(fn id ->
        %{
          user_id: id,
          messages: Map.get(messages, id, 0),
          tasks_created: Map.get(actions, {id, "created"}, 0),
          task_status_changes: Map.get(actions, {id, "status_changed"}, 0)
        }
      end)

    totals = %{
      messages: Enum.sum(Map.values(messages)) + unattributed,
      tasks_created: sum_actions(actions, "created"),
      task_status_changes: sum_actions(actions, "status_changed")
    }

    %{members: members, unattributed_messages: unattributed, totals: totals}
  end

  defp sum_actions(actions, operation) do
    for {{_actor, ^operation}, count} <- actions, reduce: 0 do
      total -> total + count
    end
  end
end
