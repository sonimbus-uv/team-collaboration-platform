defmodule SonimbusFiles.Release do
  def migrate do
    Application.load(:sonimbus_files)

    {:ok, _, _} =
      Ecto.Migrator.with_repo(SonimbusFiles.Repo, &Ecto.Migrator.run(&1, :up, all: true))

    :ok
  end
end
