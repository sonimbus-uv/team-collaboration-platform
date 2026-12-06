defmodule SonimbusFiles.Auth.PublicKeys do
  @moduledoc false

  alias SonimbusFiles.Failure
  alias SonimbusFiles.Integrations.DependencyHttp

  def fetch(url, key_id) when is_binary(url) and url != "" do
    case URI.parse(url) do
      %URI{scheme: "https", host: host, userinfo: nil} = uri when is_binary(host) ->
        fetch_key(uri, key_id)

      %URI{scheme: "http", host: host, userinfo: nil} = uri
      when host in ["localhost", "127.0.0.1", "::1"] ->
        fetch_key(uri, key_id)

      _invalid ->
        invalid_configuration()
    end
  end

  def fetch(_url, _key_id), do: invalid_configuration()

  defp invalid_configuration, do: Failure.error(:auth, :fetch_jwks, :invalid_configuration)

  defp fetch_key(url, key_id) do
    config = Application.fetch_env!(:sonimbus_files, SonimbusFiles.Auth.AccessToken)
    options = DependencyHttp.options(config[:jwks_ca_file])

    case url |> Req.get(options) |> DependencyHttp.json_body(:auth, :fetch_jwks) do
      {:ok, %{"keys" => [_ | _] = keys}} when is_list(keys) -> select_key(keys, key_id)
      {:ok, _body} -> Failure.error(:auth, :fetch_jwks, :invalid_response)
      {:error, _reason} = failure -> failure
    end
  end

  defp select_key(keys, key_id) do
    case Enum.filter(keys, &match?(%{"kid" => ^key_id}, &1)) do
      [key] -> decode_key(key)
      [] -> {:error, :unauthorized}
      _duplicates -> Failure.error(:auth, :fetch_jwks, :duplicate_key_id)
    end
  end

  defp decode_key(%{"kty" => "OKP", "crv" => "Ed25519", "x" => encoded_key} = key)
       when is_binary(encoded_key) do
    with false <- Map.has_key?(key, "d"),
         "EdDSA" <- Map.get(key, "alg", "EdDSA"),
         "sig" <- Map.get(key, "use", "sig"),
         {:ok, <<_::256>> = public_key} <- Base.url_decode64(encoded_key, padding: false) do
      {:ok, public_key}
    else
      _invalid -> invalid_key()
    end
  end

  defp decode_key(_key), do: invalid_key()

  defp invalid_key, do: Failure.error(:auth, :fetch_jwks, :invalid_public_key)
end
