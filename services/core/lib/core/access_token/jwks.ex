defmodule Core.AccessToken.JWKS do
  @moduledoc "Configura la caché de claves de Auth para Core."

  alias Sonimbus.AccessTokens.JWKS

  def child_spec(opts) do
    %{id: __MODULE__, start: {__MODULE__, :start_link, [opts]}}
  end

  def start_link(opts) do
    opts =
      opts
      |> Keyword.put_new(:name, __MODULE__)
      |> Keyword.put_new_lazy(:fetcher, &configured_fetcher/0)

    JWKS.start_link(opts)
  end

  def get_key(server \\ __MODULE__, kid), do: JWKS.get_key(server, kid)
  defdelegate parse(body), to: JWKS

  defp configured_fetcher do
    Application.fetch_env!(:core, Core.AccessToken) |> Keyword.fetch!(:jwks_fetcher)
  end
end
