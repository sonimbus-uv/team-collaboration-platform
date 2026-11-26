defmodule SonimbusFiles.Application do
  use Application

  @impl true
  def start(_type, _args) do
    Supervisor.start_link([SonimbusFiles.Repo, http_server()],
      strategy: :one_for_one,
      name: SonimbusFiles.Supervisor
    )
  end

  defp http_server do
    config = Application.fetch_env!(:sonimbus_files, SonimbusFiles.Http.Router)
    {:ok, ip} = :inet.parse_address(String.to_charlist(Keyword.fetch!(config, :ip)))

    {Bandit, plug: SonimbusFiles.Http.Router, ip: ip, port: Keyword.fetch!(config, :port)}
  end
end
