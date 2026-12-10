defmodule Sonimbus.HTTP do
  @moduledoc "Sends bounded JSON requests to configured service endpoints."

  @max_body 65_536
  @timeout 2_000
  @connect_timeout 1_000

  def request(method, url, headers, options \\ []) do
    headers = [{~c"accept", ~c"application/json"} | headers]
    request = build_request(method, String.to_charlist(url), headers, options)

    http_options = [
      timeout: @timeout,
      connect_timeout: @connect_timeout,
      autoredirect: false,
      ssl: tls_options(url, options[:cacertfile])
    ]

    case :httpc.request(method, request, http_options, body_format: :binary) do
      {:ok, {{_version, status, _reason}, _headers, body}} when byte_size(body) <= @max_body ->
        {:ok, status, body}

      _ ->
        {:error, :unavailable}
    end
  end

  defp build_request(:get, url, headers, _options), do: {url, headers}

  defp build_request(:post, url, headers, options) do
    {url, headers, ~c"application/json", Jason.encode!(Keyword.fetch!(options, :json))}
  end

  defp tls_options("https://" <> _, cacertfile) do
    [
      verify: :verify_peer,
      depth: 4,
      customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
    ] ++ trust_store(cacertfile)
  end

  defp tls_options(_url, _cacertfile), do: []

  defp trust_store(nil), do: [cacerts: :public_key.cacerts_get()]

  defp trust_store(path), do: [cacertfile: String.to_charlist(path)]
end
