:ok = Supervisor.terminate_child(Core.Supervisor, Core.Repo)
:ok = Supervisor.delete_child(Core.Supervisor, Core.Repo)

repo_config =
  :core
  |> Application.get_env(Core.Repo)
  |> Keyword.delete(:pool)
  |> Keyword.put(:pool_size, String.to_integer(System.get_env("POOL_SIZE", "10")))

Application.put_env(:core, Core.Repo, repo_config)
{:ok, _pid} = Supervisor.start_child(Core.Supervisor, Core.Repo.child_spec([]))

Core.AccessTokenHelpers.init_keypair!()

import Core.Fixtures

slots = String.to_integer(System.get_env("LOAD_SLOTS", "5"))
joiners = String.to_integer(System.get_env("LOAD_JOINERS", "20"))
writers = String.to_integer(System.get_env("LOAD_WRITERS", "10"))
port = System.get_env("PORT", "3002")

owner = user_id()
group = group_fixture(owner, %{"name" => "Carga #{System.unique_integer([:positive])}"})

for n <- 1..5, do: channel_fixture(group, owner, %{"name" => "canal-#{n}", "type" => "text"})

project = project_fixture(group, owner, %{"name" => "Proyecto de carga"})
for n <- 1..20, do: task_fixture(project, owner, %{"title" => "Tarea #{n}"})
task = task_fixture(project, owner, %{"title" => "Tarea disputada"})

invitation = invitation_fixture(group, owner, %{"max_uses" => slots})

writer_ids =
  for _ <- 1..writers do
    id = user_id()
    member_fixture(group, id, :member)
    id
  end

token = &Core.AccessTokenHelpers.token_for/1

fixtures = %{
  base_url: "http://127.0.0.1:#{port}",
  group_id: group.id,
  project_id: project.id,
  task_id: task.id,
  task_version: task.version,
  invitation_code: invitation.code,
  slots: slots,
  owner_token: token.(owner),
  writer_tokens: Enum.map(writer_ids, token),
  joiner_tokens: for(_ <- 1..joiners, do: token.(user_id()))
}

File.write!(
  Path.join(__DIR__, "fixtures.json"),
  Jason.encode!(fixtures)
)

IO.puts("LOAD_FIXTURES_READY")
Process.sleep(:infinity)
