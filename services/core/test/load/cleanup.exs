Ecto.Adapters.SQL.Sandbox.mode(Core.Repo, :auto)

path = Path.join(__DIR__, "fixtures.json")

if File.exists?(path) do
  %{"group_id" => group_id} = path |> File.read!() |> Jason.decode!()
  Core.ConcurrencyCase.cleanup_group(group_id)
  File.rm!(path)
  IO.puts("LOAD_CLEANED #{group_id}")
end
