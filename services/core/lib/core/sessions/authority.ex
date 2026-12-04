defmodule Core.Sessions.Authority do
  @moduledoc false

  @timeout 1_100
  @connect_timeout 400
  @max_body 4_096

  def configured?, do: config() != nil

  def check(session_id, account_id) do
    %{url: url, credential: credential, ca_file: ca_file} = config()

    request = {
      String.to_charlist(url),
      [{~c"authorization", String.to_charlist("Bearer " <> credential)}],
      ~c"application/json",
      Jason.encode!(%{sid: session_id, account_id: account_id})
    }

    http_options = [
      timeout: @timeout,
      connect_timeout: @connect_timeout,
      autoredirect: false,
      ssl: ssl_options(ca_file)
    ]

    with {:ok, {{_, 200, _}, _, body}} when byte_size(body) <= @max_body <-
           :httpc.request(:post, request, http_options, body_format: :binary),
         {:ok, %{"sid" => ^session_id, "account_id" => ^account_id} = result} <-
           Jason.decode(body) do
      status(result)
    else
      _ -> {:error, :unavailable}
    end
  end

  defp config, do: Application.get_env(:core, __MODULE__)

  defp ssl_options(nil), do: tls_verification() ++ [cacerts: :public_key.cacerts_get()]

  defp ssl_options(path) do
    tls_verification() ++ [cacertfile: String.to_charlist(path)]
  end

  defp tls_verification do
    [
      verify: :verify_peer,
      depth: 4,
      customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
    ]
  end

  defp status(%{"active" => false, "session_expires_at" => nil}), do: {:error, :revoked}

  defp status(%{"active" => true, "session_expires_at" => expiry}) when is_binary(expiry) do
    case DateTime.from_iso8601(expiry) do
      {:ok, instant, _} -> {:ok, DateTime.to_unix(instant, :millisecond)}
      _ -> {:error, :unavailable}
    end
  end

  defp status(_result), do: {:error, :unavailable}
end
