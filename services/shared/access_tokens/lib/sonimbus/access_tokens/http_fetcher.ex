defmodule Sonimbus.AccessTokens.HTTPFetcher do
  @moduledoc """
  Descarga el JWKS de Auth con `:httpc` (OTP), sin dependencias nuevas. Con
  HTTPS verifica la cadena y el nombre del servidor con los certificados del
  sistema. Respuesta de hasta 64 KiB, como el límite de Auth.
  """

  alias Sonimbus.HTTP

  def fetch(url, options \\ []) when is_binary(url) do
    case HTTP.request(:get, url, [], options) do
      {:ok, 200, body} -> {:ok, body}
      _ -> :error
    end
  end
end
