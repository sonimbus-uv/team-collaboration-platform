defmodule SonimbusReports.MessagesTest do
  use ExUnit.Case, async: false

  import Ecto.Query
  alias Ecto.Adapters.SQL.Sandbox
  alias SonimbusReports.{Messages, Repo}
  alias SonimbusReports.MessageStorage.{Collection, DailyCount, Event}

  setup context do
    unless context[:concurrent], do: :ok = Sandbox.checkout(Repo)
    :ok
  end

  test "separates groups and assigns late events by occurrence at the Mexico City day boundary" do
    assert :ok = Messages.start_collection(~U[2026-11-20 06:00:00Z])
    first_group = Ecto.UUID.generate()
    other_group = Ecto.UUID.generate()

    assert {:ok, :recorded} = Messages.ingest(event(first_group, "2026-11-22T06:00:00Z"))
    late = event(first_group, "2026-11-22T05:59:59Z")
    assert {:ok, :recorded} = Messages.ingest(late)
    assert {:ok, :duplicate} = Messages.ingest(late)
    assert {:ok, :recorded} = Messages.ingest(event(other_group, "2026-11-22T06:00:00Z"))

    assert %{total: 2, days: [%{count: 1}, %{count: 1}]} =
             report(first_group, "2026-11-21", "2026-11-22")

    assert %{total: 1, days: [%{count: 0}, %{count: 1}]} =
             report(other_group, "2026-11-21", "2026-11-22")
  end

  test "does not infer coverage from an event and requires an explicit start" do
    group_id = Ecto.UUID.generate()
    message = event(group_id, "2026-11-21T15:00:00Z")

    assert {:error, :collection_not_started} = Messages.ingest(message)

    assert %{collection_started_at: nil, total: nil, days: [%{coverage: :none, count: nil}]} =
             report(group_id, "2026-11-21", "2026-11-21")

    assert :ok = Messages.start_collection(~U[2026-11-21 18:00:00Z])
    assert {:error, :already_started} = Messages.start_collection(~U[2026-11-21 06:00:00Z])
    assert {:ok, :outside_coverage} = Messages.ingest(message)
    assert Repo.aggregate(Event, :count) == 0
  end

  test "uses historical IANA rules for a Mexico City summer day" do
    assert :ok = Messages.start_collection(~U[2022-06-01 05:00:00Z])
    group_id = Ecto.UUID.generate()

    for instant <- ["2022-06-02T04:59:59.999999Z", "2022-06-02T05:00:00Z", "2022-06-02T05:01:00Z"] do
      assert {:ok, :recorded} = Messages.ingest(event(group_id, instant))
    end

    assert %{total: 3, days: [%{count: 1}, %{count: 2}]} =
             report(group_id, "2022-06-01", "2022-06-02")
  end

  test "distinguishes uncovered, partial, and fully covered zero-activity days" do
    assert :ok = Messages.start_collection(~U[2026-11-21 18:00:00Z])

    assert %{
             time_zone: "America/Mexico_City",
             total: 0,
             days: [
               %{coverage: :none, count: nil},
               %{coverage: :partial, count: 0},
               %{coverage: :full, count: 0},
               %{coverage: :partial, count: 0},
               %{coverage: :none, count: nil}
             ]
           } = report(Ecto.UUID.generate(), "2026-11-20", "2026-11-24")
  end

  test "collection starting exactly at local midnight fully covers the first elapsed day" do
    assert :ok = Messages.start_collection(~U[2026-11-21 06:00:00Z])

    assert %{days: [%{coverage: :full, count: 0}]} =
             report(Ecto.UUID.generate(), "2026-11-21", "2026-11-21")
  end

  test "validates inclusive calendar ranges and rejects invalid or reversed dates" do
    assert {:ok, one} = Messages.validate_period("2026-01-01", "2026-01-01")
    assert Enum.count(one) == 1
    assert {:ok, month} = Messages.validate_period("2026-01-16", "2026-02-15")
    assert Enum.count(month) == 31

    for {first, last} <- [
          {"2026-01-16", "2026-02-16"},
          {"2026-01-02", "2026-01-01"},
          {"2026-02-30", "2026-03-01"},
          {"2026-01-01", "2026-01-1"},
          {nil, "2026-01-01"}
        ] do
      assert {:error, :invalid_period} = Messages.validate_period(first, last)
    end
  end

  @tag :concurrent
  test "commits a concurrently redelivered event exactly once across independent connections" do
    group_id = Ecto.UUID.generate()
    message = event(group_id, "2026-11-21T08:00:00Z")

    Sandbox.unboxed_run(Repo, fn ->
      assert :ok = Messages.start_collection(~U[2026-11-21 06:00:00Z])
    end)

    try do
      parent = self()

      tasks =
        for _ <- 1..2 do
          Task.async(fn ->
            Sandbox.unboxed_run(Repo, fn ->
              send(parent, {:ready, self()})

              receive do
                :ingest -> Messages.ingest(message)
              after
                5_000 -> exit(:test_barrier_timeout)
              end
            end)
          end)
        end

      for task <- tasks do
        pid = task.pid
        assert_receive {:ready, ^pid}, 5_000
      end

      Enum.each(tasks, &send(&1.pid, :ingest))

      assert Enum.sort(Task.await_many(tasks)) == [{:ok, :duplicate}, {:ok, :recorded}]

      Sandbox.unboxed_run(Repo, fn ->
        assert %{total: 1} = report(group_id, "2026-11-21", "2026-11-21")
        assert Repo.aggregate(from(e in Event, where: e.group_id == ^group_id), :count) == 1
      end)
    after
      Sandbox.unboxed_run(Repo, fn ->
        Repo.delete_all(from(d in DailyCount, where: d.group_id == ^group_id))
        Repo.delete_all(from(e in Event, where: e.group_id == ^group_id))
        Repo.delete_all(from(c in Collection, where: c.id == 1))
      end)
    end
  end

  defp report(group_id, first, last) do
    assert {:ok, period} = Messages.validate_period(first, last)
    assert {:ok, report} = Messages.report(group_id, period, ~U[2026-11-23 18:00:00Z])
    report
  end

  defp event(group_id, occurred_at) do
    %{
      "event_id" => Ecto.UUID.generate(),
      "type" => "message.created",
      "version" => 1,
      "payload" => %{
        "message_id" => Ecto.UUID.generate(),
        "group_id" => group_id,
        "occurred_at" => occurred_at
      }
    }
  end
end
