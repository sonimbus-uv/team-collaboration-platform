defmodule Core.Sessions do
  use GenServer

  @table __MODULE__
  @sweep_ms 300_000
  @margin_seconds 3_600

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

  @impl true
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, read_concurrency: true])
    schedule_sweep()
    {:ok, %{}}
  end

  @impl true
  def handle_info(:sweep, state) do
    now = System.system_time(:second)
    :ets.select_delete(@table, [{{:_, :"$1"}, [{:<, :"$1", now}], [true]}])
    schedule_sweep()
    {:noreply, state}
  end

  defp schedule_sweep, do: Process.send_after(self(), :sweep, @sweep_ms)
end
