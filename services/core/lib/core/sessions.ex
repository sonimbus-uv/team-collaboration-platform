defmodule Core.Sessions do
  use GenServer

  alias Core.Sessions.Authority

  @table __MODULE__
  @sweep_ms 300_000
  @margin_seconds 3_600
  @positive_cache __MODULE__.PositiveCache
  @lease_ms 5_000
  @socket_check_ms 3_000

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  def revoke(session_id, expires_at) when is_binary(session_id) and is_integer(expires_at) do
    :ets.insert(@table, {session_id, expires_at + @margin_seconds})
    :ok
  end

  def revoked?(session_id) when is_binary(session_id) do
    case :ets.lookup(@table, session_id) do
      [{_, until}] -> until > System.system_time(:second)
      [] -> false
    end
  end

  def revoked?(_session_id), do: false

  def authorize(%{session_id: sid, user_id: account_id}) do
    cond do
      revoked?(sid) -> {:error, :revoked}
      not Authority.configured?() -> :ok
      true -> authorize_with_lease(sid, account_id)
    end
  rescue
    # The ETS tables can disappear briefly if their owner is restarting.
    ArgumentError -> {:error, :unavailable}
  end

  def watch_socket(claims, transport) when is_pid(transport) do
    if Authority.configured?() do
      case Task.Supervisor.start_child(Core.TaskSupervisor, fn ->
             watch(claims, transport, Process.monitor(transport))
           end) do
        {:ok, _pid} -> :ok
        {:error, _reason} -> {:error, :unavailable}
      end
    else
      :ok
    end
  end

  def watch_socket(_claims, _transport), do: :ok

  defp authorize_with_lease(sid, account_id) do
    key = {sid, account_id}
    started = System.monotonic_time(:millisecond)

    case :ets.lookup(@positive_cache, key) do
      [{^key, deadline}] when deadline > started ->
        if revoked?(sid), do: {:error, :revoked}, else: :ok

      _ ->
        with {:ok, expires} <- Authority.check(sid, account_id) do
          now = System.monotonic_time(:millisecond)
          remaining = expires - System.system_time(:millisecond)
          deadline = min(started + @lease_ms, now + remaining)

          cond do
            revoked?(sid) or remaining <= 0 ->
              {:error, :revoked}

            deadline <= now ->
              {:error, :unavailable}

            true ->
              :ets.insert(@positive_cache, {key, deadline})
              if revoked?(sid), do: {:error, :revoked}, else: :ok
          end
        end
    end
  end

  defp watch(claims, transport, monitor) do
    receive do
      {:DOWN, ^monitor, :process, _transport, _reason} -> :ok
    after
      @socket_check_ms ->
        if System.system_time(:second) < claims.expires_at and authorize(claims) == :ok do
          watch(claims, transport, monitor)
        else
          send(transport, :socket_drain)
        end
    end
  end

  @impl true
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, read_concurrency: true])
    :ets.new(@positive_cache, [:named_table, :public, read_concurrency: true])
    schedule_sweep()
    {:ok, %{}}
  end

  @impl true
  def handle_info(:sweep, state) do
    now = System.system_time(:second)
    :ets.select_delete(@table, [{{:_, :"$1"}, [{:<, :"$1", now}], [true]}])
    monotonic = System.monotonic_time(:millisecond)
    :ets.select_delete(@positive_cache, [{{:_, :"$1"}, [{:"=<", :"$1", monotonic}], [true]}])
    schedule_sweep()
    {:noreply, state}
  end

  defp schedule_sweep, do: Process.send_after(self(), :sweep, @sweep_ms)
end
