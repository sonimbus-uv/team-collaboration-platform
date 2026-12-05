defmodule Mix.Tasks.Core.InjectEvent do
  use Mix.Task

  @switches [
    event_id: :string,
    sid: :string,
    account_id: :string,
    reason: :string,
    expires_in: :integer,
    user_id: :string,
    display_name: :string,
    avatar_id: :string,
    status: :string,
    version: :integer
  ]

  @impl true
  def run([type | args]) do
    Mix.Task.run("app.start")
    {opts, _rest, _invalid} = OptionParser.parse(args, strict: @switches)

    with {:ok, envelope} <- Core.Events.Inject.build(type, opts),
         {:ok, result} <- Core.Events.apply_body(Jason.encode!(envelope)) do
      Mix.shell().info("#{result} #{envelope["event_id"]}")
    else
      {:error, reason} -> Mix.raise("event rejected: #{inspect(reason)}")
    end
  end

  def run([]),
    do: Mix.raise("usage: mix core.inject_event <session.revoked|user.updated> [options]")
end
