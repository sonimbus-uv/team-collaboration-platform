defmodule Core.AccessToken do
  @moduledoc "Verifica la firma y los claims del access JWT de Auth para Core."

  alias Core.AccessToken.JWKS
  alias Sonimbus.AccessTokens

  @audience "sonimbus-core"

  def audience, do: @audience

  def verify(token, opts \\ []) do
    opts =
      opts
      |> Keyword.put_new_lazy(:issuer, &configured_issuer/0)
      |> Keyword.put(:audience, @audience)
      |> Keyword.put_new(:jwks, JWKS)

    AccessTokens.verify(token, opts)
  end

  defp configured_issuer do
    Application.fetch_env!(:core, __MODULE__) |> Keyword.fetch!(:issuer)
  end
end
