defmodule SonimbusFiles.Release do
  @moduledoc "Runs database migrations from the Files release."

  def migrate do
    Application.load(:sonimbus_files)

    {:ok, _, _} =
      Ecto.Migrator.with_repo(
        SonimbusFiles.Persistence.Repo,
        &Ecto.Migrator.run(&1, :up, all: true)
      )

    :ok
  end
end
