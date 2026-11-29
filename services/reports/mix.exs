defmodule SonimbusReports.MixProject do
  use Mix.Project

  def project do
    [
      app: :sonimbus_reports,
      version: "0.1.0",
      elixir: "~> 1.20",
      start_permanent: Mix.env() == :prod,
      elixirc_paths: elixirc_paths(Mix.env()),
      deps: [
        {:phoenix, "~> 1.8.16"},
        {:bandit, "~> 1.5"},
        {:ecto_sql, "~> 3.13"},
        {:postgrex, "~> 0.21"},
        {:jason, "~> 1.4"},
        {:tzdata, "~> 1.1"}
      ]
    ]
  end

  def application do
    [mod: {SonimbusReports.Application, []}, extra_applications: [:logger]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]
end
