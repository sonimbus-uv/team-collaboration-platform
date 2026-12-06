defmodule SonimbusReports.Tasks do
  @moduledoc "Projects task status at the close of a calendar period."

  alias SonimbusReports.{ReportWindow, TaskStorage}

  @statuses ~w(pending in_progress done)
  @operations ~w(created status_changed archived deleted restored)

  def ingest(%{
        "type" => "task.reporting_baseline",
        "version" => 1,
        "event_id" => id,
        "payload" => payload
      }) do
    with %{"group_id" => group, "observed_at" => time, "tasks" => tasks} <- payload,
         {:ok, event_id} <- uuid(id),
         {:ok, group_id} <- uuid(group),
         {:ok, observed_at} <- instant(time),
         {:ok, items} <- baseline_items(tasks, group_id) do
      TaskStorage.record_baseline(
        %{event_id: event_id, group_id: group_id, observed_at: observed_at},
        items
      )
    else
      _ -> {:error, :invalid_event}
    end
  end

  def ingest(%{
        "type" => "task.reporting_updated",
        "version" => 1,
        "event_id" => id,
        "payload" => payload
      }) do
    with %{
           "group_id" => group,
           "actor_id" => actor,
           "occurred_at" => time,
           "operation" => operation
         } <- payload,
         true <- operation in @operations,
         {:ok, event_id} <- uuid(id),
         {:ok, group_id} <- uuid(group),
         {:ok, actor_id} <- uuid(actor),
         {:ok, occurred_at} <- instant(time),
         {:ok, task} <- task_state(payload) do
      event =
        Map.merge(task, %{
          event_id: event_id,
          group_id: group_id,
          actor_id: actor_id,
          occurred_at: occurred_at,
          operation: operation
        })

      TaskStorage.record_event(event)
    else
      _ -> {:error, :invalid_event}
    end
  end

  def ingest(_envelope), do: {:error, :invalid_event}

  def report(group_id, %Date.Range{} = period, now \\ DateTime.utc_now()) do
    zone = Application.fetch_env!(:sonimbus_reports, :time_zone)
    {_from, until_at} = ReportWindow.bounds(period, zone)
    today = now |> DateTime.shift_zone!(zone) |> DateTime.to_date()

    report = %{start_date: period.first, end_date: period.last, time_zone: zone}

    with {:ok, baseline} <- TaskStorage.baseline(group_id) do
      summarize(report, baseline, today, now, until_at)
    end
  end

  defp summarize(report, baseline, today, now, until_at) do
    as_of = ReportWindow.earlier(now, until_at)

    with %{observed_at: observed_at} <- baseline,
         true <- Date.compare(report.end_date, today) != :gt,
         :lt <- DateTime.compare(observed_at, as_of) do
      count_states(report, baseline, as_of, until_at)
    else
      _ ->
        {:ok,
         Map.merge(report, %{coverage: :none, observed_until: nil, statuses: nil, total: nil})}
    end
  end

  defp count_states(report, baseline, as_of, until_at) do
    with {:ok, counts} <- TaskStorage.state_counts(baseline, as_of) do
      statuses = Map.new(@statuses, &{&1, Map.get(counts, &1, 0)})
      coverage = if DateTime.compare(as_of, until_at) == :eq, do: :full, else: :partial

      {:ok,
       Map.merge(report, %{
         coverage: coverage,
         observed_until: as_of,
         statuses: statuses,
         total: statuses |> Map.values() |> Enum.sum()
       })}
    end
  end

  defp baseline_items(tasks, group_id) when is_list(tasks) do
    tasks
    |> Enum.reduce_while({%{}, []}, fn item, {seen, items} ->
      case task_state(item) do
        {:ok, %{task_id: id} = task} when not is_map_key(seen, id) ->
          {:cont, {Map.put(seen, id, true), [Map.put(task, :group_id, group_id) | items]}}

        _ ->
          {:halt, :error}
      end
    end)
    |> case do
      {_seen, items} -> {:ok, items}
      :error -> :error
    end
  end

  defp baseline_items(_tasks, _group_id), do: :error

  defp task_state(%{"task_id" => id, "task_version" => version, "status" => status})
       when is_integer(version) and version in 1..9_223_372_036_854_775_807 and
              status in @statuses do
    with {:ok, task_id} <- uuid(id),
         do: {:ok, %{task_id: task_id, version: version, status: status}}
  end

  defp task_state(_payload), do: :error

  defp uuid(value) when is_binary(value) and byte_size(value) == 36, do: Ecto.UUID.cast(value)
  defp uuid(_value), do: :error

  defp instant(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, %{microsecond: {microseconds, _precision}} = datetime, 0} ->
        {:ok, %{datetime | microsecond: {microseconds, 6}}}

      _ ->
        :error
    end
  end

  defp instant(_value), do: :error
end
