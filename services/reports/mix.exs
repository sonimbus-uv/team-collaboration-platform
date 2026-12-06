defmodule SonimbusReports.MixProject do
  use Mix.Project

  def project do
    [
      app: :sonimbus_reports,
      version: "0.1.0",
      elixir: "~> 1.20",
      start_permanent: Mix.env() == :prod,
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [lint: ["format --check-formatted", "credo", "dialyzer"]],
      dialyzer: [plt_add_apps: [:mix]],
      test_coverage: [
        summary: [threshold: 70],
        ignore_modules: [SonimbusReports.TestPermissions, SonimbusReports.TestSession]
      ],
      deps: [
        {:sonimbus_access_tokens, path: "../shared/access_tokens"},
        {:amqp, "~> 4.3"},
        {:broadway, "~> 1.3"},
        {:broadway_rabbitmq, "~> 0.8.2"},
        {:phoenix, "~> 1.8.16"},
        {:bandit, "~> 1.5"},
        {:ecto_sql, "~> 3.13"},
        {:postgrex, "~> 0.21"},
        {:jason, "~> 1.4"},
        {:pdf, "~> 0.8.2"},
        {:tzdata, "~> 1.1"},
        {:credo, "~> 1.7.19", only: [:dev, :test], runtime: false},
        {:dialyxir, "~> 1.4.9", only: [:dev, :test], runtime: false}
      ]
    ]
  end

  def application do
    [mod: {SonimbusReports.Application, []}, extra_applications: [:logger]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]
end
