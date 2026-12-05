defmodule SonimbusFiles.MixProject do
  use Mix.Project

  def project do
    [
      app: :sonimbus_files,
      version: "0.1.0",
      elixir: "~> 1.20",
      start_permanent: Mix.env() == :prod,
      deps: [
        {:bandit, "~> 1.5"},
        {:broadway_rabbitmq, "~> 0.8.2"},
        {:ecto_sql, "~> 3.13"},
        {:jason, "~> 1.4"},
        {:plug, "~> 1.20"},
        {:postgrex, "~> 0.21"},
        {:req, "~> 0.7.5"}
      ]
    ]
  end

  def application do
    [mod: {SonimbusFiles.Application, []}, extra_applications: [:logger, :crypto]]
  end
end
