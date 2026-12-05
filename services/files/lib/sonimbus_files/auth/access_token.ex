defmodule SonimbusFiles.Auth.AccessToken do
  @moduledoc false

  alias SonimbusFiles.Auth.PublicKeys
  alias SonimbusFiles.Failure

  @audience "sonimbus-files"
  @max_token_bytes 8_192
  @max_lifetime_seconds 900
  @clock_skew_seconds 30
  @unsupported_headers ~w(crit jku x5u jwk x5c)

  def verify(token) when is_binary(token) and byte_size(token) <= @max_token_bytes do
    config = Application.fetch_env!(:sonimbus_files, __MODULE__)

    with {:ok, issuer} <- configured_issuer(config[:issuer]),
         [header_segment, claims_segment, signature_segment] <- String.split(token, ".", parts: 4),
         {:ok, header} <- decode_object(header_segment),
         {:ok, key_id} <- validate_header(header),
         {:ok, <<_::512>> = signature} <- decode_segment(signature_segment),
         {:ok, identity} <- validate_claims(claims_segment, issuer),
         {:ok, key} <- PublicKeys.fetch(config[:jwks_url], key_id),
         signing_input = header_segment <> "." <> claims_segment,
         true <- :crypto.verify(:eddsa, :none, signing_input, signature, [key, :ed25519]) do
      {:ok, identity}
    else
      {:error, %Failure{}} = failure -> failure
      _invalid -> {:error, :unauthorized}
    end
  end

  def verify(_token), do: {:error, :unauthorized}

  defp configured_issuer(issuer) when is_binary(issuer) and issuer != "", do: {:ok, issuer}
  defp configured_issuer(_issuer), do: Failure.error(:auth, :verify_access_token, :missing_issuer)

  defp validate_header(%{"alg" => "EdDSA", "typ" => "at+jwt", "kid" => key_id} = header)
       when is_binary(key_id) and key_id != "" do
    if Enum.any?(@unsupported_headers, &Map.has_key?(header, &1)) do
      :error
    else
      {:ok, key_id}
    end
  end

  defp validate_header(_header), do: :error

  defp validate_claims(segment, issuer) do
    with {:ok,
          %{
            "iss" => ^issuer,
            "aud" => audience,
            "sub" => subject,
            "sid" => session,
            "jti" => jwt_id,
            "iat" => issued_at,
            "exp" => expires_at
          }} <- decode_object(segment),
         true <- valid_audience?(audience) and valid_lifetime?(issued_at, expires_at),
         true <- Enum.all?([subject, session, jwt_id], &canonical_uuid?/1) do
      {:ok, %{user_id: subject, session_id: session}}
    else
      _invalid -> :error
    end
  end

  defp valid_audience?(audience) when is_list(audience),
    do: @audience in audience and Enum.all?(audience, &is_binary/1)

  defp valid_audience?(_audience), do: false

  defp valid_lifetime?(issued_at, expires_at)
       when is_integer(issued_at) and is_integer(expires_at) do
    now = System.system_time(:second)

    issued_at < expires_at and expires_at <= issued_at + @max_lifetime_seconds and
      issued_at <= now + @clock_skew_seconds and now < expires_at
  end

  defp valid_lifetime?(_issued_at, _expires_at), do: false

  defp canonical_uuid?(value) when is_binary(value),
    do: Ecto.UUID.cast(value) == {:ok, value}

  defp canonical_uuid?(_value), do: false

  defp decode_object(segment) do
    with {:ok, bytes} <- decode_segment(segment),
         {:ok, %Jason.OrderedObject{values: entries}} <-
           Jason.decode(bytes, objects: :ordered_objects),
         object = Map.new(entries),
         true <- map_size(object) == length(entries) do
      {:ok, object}
    end
  end

  defp decode_segment(segment), do: Base.url_decode64(segment, padding: false)
end
