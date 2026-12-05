defmodule SonimbusFiles.Auth.PublicKeys do
  @timeout_ms 1_500

  def fetch(url, key_id) when is_binary(url) and url != "" do
    case URI.parse(url) do
      %URI{scheme: "https", host: host, userinfo: nil} = uri when is_binary(host) ->
        fetch_key(uri, key_id)

      %URI{scheme: "http", host: host, userinfo: nil} = uri
      when host in ["localhost", "127.0.0.1", "::1"] ->
        fetch_key(uri, key_id)

      _invalid ->
        {:error, :unavailable}
    end
  end

  def fetch(_url, _key_id), do: {:error, :unavailable}

  defp fetch_key(url, key_id) do
    case Req.get(url,
           connect_options: connection_options(),
           receive_timeout: @timeout_ms,
           compressed: false,
           redirect: false,
           retry: false
         ) do
      {:ok, %Req.Response{status: 200, body: %{"keys" => [_ | _] = keys}}} when is_list(keys) ->
        select_key(keys, key_id)

      _failure ->
        {:error, :unavailable}
    end
  end

  defp connection_options do
    config = Application.fetch_env!(:sonimbus_files, SonimbusFiles.Auth.AccessToken)

    case config[:jwks_ca_file] do
      nil -> [timeout: @timeout_ms]
      path -> [timeout: @timeout_ms, transport_opts: [cacertfile: path]]
    end
  end

  defp select_key(keys, key_id) do
    case Enum.filter(keys, &match?(%{"kid" => ^key_id}, &1)) do
      [key] -> decode_key(key)
      [] -> {:error, :unauthorized}
      _duplicates -> {:error, :unavailable}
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
      _invalid -> {:error, :unavailable}
    end
  end

  defp decode_key(_key), do: {:error, :unavailable}
end
