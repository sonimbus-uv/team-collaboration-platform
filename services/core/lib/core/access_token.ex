defmodule Core.AccessToken do
  @moduledoc """
  Verificación del access JWT de Auth según `contracts/token-profile.md`
  (D-07, D-16).

  - Encabezado: `alg` exactamente `EdDSA`, `typ` `at+jwt` y `kid`. Se rechazan
    `crit`, `jku`, `x5u`, `jwk` y `x5c`: la clave sale solo del JWKS
    configurado (`Core.AccessToken.JWKS`).
  - Firma Ed25519 con `:crypto`, antes de mirar los claims.
  - Claims: `iss` exacto, `aud` como arreglo que incluye `sonimbus-core`,
    `sub`, `sid` y `jti` UUID, `iat` y `exp` enteros con
    `iat < exp <= iat + 900`, `exp` estricto y hasta 30 s de tolerancia solo
    para un `iat` futuro.
  - Campos duplicados en el encabezado o en los claims invalidan el token.

  Core.Sessions comprueba la vigencia de la sesión cuando la autoridad de Auth
  está configurada.

  Nunca registra el token ni sus partes.
  """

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
