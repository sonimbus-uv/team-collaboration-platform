defmodule Sonimbus.AccessTokens.MixProject do
  use Mix.Project

  def project do
    [app: :sonimbus_access_tokens, version: "0.1.0", elixir: "~> 1.17", deps: deps()]
  end

  def application do
    [extra_applications: [:crypto, :inets, :logger, :public_key, :ssl]]
  end

  defp deps do
    [{:ecto, "~> 3.13"}, {:jason, "~> 1.4"}]
  end
end
