defmodule Core.AccessToken.HTTPFetcher do
  @moduledoc "Applies Core's configured CA when fetching the Auth JWKS."

  def fetch(url) do
    Sonimbus.AccessTokens.HTTPFetcher.fetch(url, cacertfile: System.get_env("CORE_JWKS_CA_FILE"))
  end
end
