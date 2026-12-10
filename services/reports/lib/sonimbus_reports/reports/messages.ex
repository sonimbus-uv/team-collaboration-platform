defmodule SonimbusReports.Messages do
  @moduledoc "Collects message creation events and reads daily counts for one group."

  require Logger

  alias SonimbusReports.MessageStorage

  def start_collection(%DateTime{} = started_at) do
    {:ok, started_at} = DateTime.shift_zone(started_at, "Etc/UTC")

    if DateTime.compare(started_at, DateTime.utc_now()) == :gt do
      {:error, :future_start}
    else
      MessageStorage.start_collection(with_microseconds(started_at), time_zone())
    end
  end

  def ingest(%{
        "type" => "message.created",
        "version" => 1,
        "event_id" => event_id,
        "payload" =>
          %{
            "message_id" => message_id,
            "group_id" => group_id,
            "occurred_at" => occurred_at
          } = payload
      }) do
    with {:ok, event_id} <- uuid(event_id),
         {:ok, message_id} <- uuid(message_id),
         {:ok, group_id} <- uuid(group_id),
         {:ok, author_id} <- author_id(payload),
         true <- is_binary(occurred_at),
         {:ok, occurred_at, 0} <- DateTime.from_iso8601(occurred_at) do
      put_event(%{
        event_id: event_id,
        message_id: message_id,
        group_id: group_id,
        author_id: author_id,
        occurred_at: with_microseconds(occurred_at)
      })
    else
      _ -> {:error, :invalid_event}
    end
  end

  def ingest(_event), do: {:error, :invalid_event}

  defp author_id(%{"author_id" => id}), do: uuid(id)
  defp author_id(_payload), do: {:ok, nil}

  def validate_period(start_date, end_date) do
    with {:ok, first} <- iso_date(start_date),
         {:ok, last} <- iso_date(end_date),
         true <- Date.compare(first, last) != :gt,
         true <- Date.diff(last, first) < 31 do
      {:ok, Date.range(first, last)}
    else
      _ -> {:error, :invalid_period}
    end
  end

  def report(group_id, %Date.Range{} = period, now \\ DateTime.utc_now()) do
    with {:ok, group_id} <- uuid(group_id),
         {:ok, collection} <- collection(),
         {:ok, counts} <- counts(collection, group_id, period) do
      {:ok, summarize(period, collection, counts, now)}
    end
  end

  defp counts(nil, _group_id, _period), do: {:ok, %{}}

  defp counts(_collection, group_id, period) do
    MessageStorage.counts(group_id, period.first, period.last)
  end

  defp summarize(period, collection, counts, now) do
    zone = time_zone()
    today = now |> DateTime.shift_zone!(zone) |> DateTime.to_date()
    local_start = collection && DateTime.shift_zone!(collection.started_at, zone)

    days =
      Enum.map(period, fn date ->
        case day_coverage(date, local_start, today) do
          :none -> %{date: date, coverage: :none, count: nil}
          coverage -> %{date: date, coverage: coverage, count: Map.get(counts, date, 0)}
        end
      end)

    observed_counts = for %{count: count} <- days, is_integer(count), do: count

    %{
      start_date: period.first,
      end_date: period.last,
      time_zone: zone,
      collection_started_at: collection && collection.started_at,
      days: days,
      total: if(observed_counts == [], do: nil, else: Enum.sum(observed_counts))
    }
  end

  defp put_event(event) do
    case collection() do
      {:ok, %{started_at: started_at, time_zone: zone}} -> record(event, started_at, zone)
      {:ok, nil} -> {:error, :collection_not_started}
      {:error, _reason} = error -> error
    end
  end

  defp record(event, started_at, zone) do
    if DateTime.compare(event.occurred_at, started_at) == :lt do
      {:ok, :outside_coverage}
    else
      day = event.occurred_at |> DateTime.shift_zone!(zone) |> DateTime.to_date()
      MessageStorage.record(event, day)
    end
  end

  def collection do
    zone = time_zone()

    case MessageStorage.collection() do
      {:ok, nil} ->
        {:ok, nil}

      {:ok, %{time_zone: ^zone} = collection} ->
        {:ok, collection}

      {:ok, _collection} ->
        Logger.error("Reports collection time zone differs from runtime configuration",
          operation: :read_collection
        )

        {:error, :collection_time_zone_mismatch}

      {:error, :storage_unavailable} = error ->
        error
    end
  end

  defp day_coverage(_date, nil, _today), do: :none

  defp day_coverage(date, local_start, today) do
    start_day = DateTime.to_date(local_start)

    cond do
      Date.compare(date, start_day) == :lt or Date.compare(date, today) == :gt -> :none
      date == today -> :partial
      date == start_day and not first_instant_of_day?(local_start, start_day) -> :partial
      true -> :full
    end
  end

  defp first_instant_of_day?(local_start, date) do
    boundary =
      case DateTime.new(date, ~T[00:00:00], local_start.time_zone) do
        {:ok, midnight} -> midnight
        {:ambiguous, first, _second} -> first
        {:gap, _previous, first} -> first
      end

    DateTime.compare(local_start, boundary) == :eq
  end

  defp uuid(value) when is_binary(value) and byte_size(value) == 36, do: Ecto.UUID.cast(value)

  defp uuid(_value), do: :error

  defp with_microseconds(%DateTime{microsecond: {microsecond, _}} = datetime),
    do: %{datetime | microsecond: {microsecond, 6}}

  defp iso_date(value) when is_binary(value) and byte_size(value) == 10,
    do: Date.from_iso8601(value)

  defp iso_date(_value), do: {:error, :invalid_date}

  defp time_zone, do: Application.fetch_env!(:sonimbus_reports, :time_zone)
end
