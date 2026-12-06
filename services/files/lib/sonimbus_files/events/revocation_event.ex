defmodule SonimbusFiles.Events.RevocationEvent do
  @moduledoc false

  alias SonimbusFiles.Failure

  @size_limit 8_192
  @client_types ~w(desktop mobile)
  @revocation_reasons ~w(logout superseded expired refresh_reuse password_changed admin)

  def decode(body) when is_binary(body) and byte_size(body) <= @size_limit do
    with {:ok, envelope} <- Jason.decode(body),
         {:ok, event_id, payload} <- parse_envelope(envelope),
         {:ok, session_id, expires_at} <- parse_payload(payload) do
      {:ok, %{event_id: event_id, session_id: session_id, expires_at: expires_at}}
    else
      {:error, %Jason.DecodeError{}} -> invalid(:invalid_event_json)
      {:error, reason} -> invalid(reason)
    end
  end

  def decode(_body), do: invalid(:invalid_event_size)

  defp parse_envelope(
         %{
           "type" => "session.revoked",
           "version" => 1,
           "event_id" => id,
           "occurred_at" => occurred_at,
           "payload" => payload
         } = envelope
       )
       when map_size(envelope) == 5 do
    with {:ok, event_id} <- parse_id(id),
         {:ok, _occurred_at, 0} <- parse_time(occurred_at) do
      {:ok, event_id, payload}
    else
      _invalid -> {:error, :invalid_event_envelope}
    end
  end

  defp parse_envelope(_envelope), do: {:error, :invalid_event_envelope}

  defp parse_payload(
         %{
           "sid" => sid,
           "account_id" => account_id,
           "client_type" => client_type,
           "reason" => reason,
           "revoked_at" => revoked_at,
           "session_expires_at" => expires_at
         } = payload
       )
       when map_size(payload) == 6 and client_type in @client_types and
              reason in @revocation_reasons do
    with {:ok, session_id} <- parse_id(sid),
         {:ok, _account_id} <- parse_id(account_id),
         {:ok, _revoked_at, 0} <- parse_time(revoked_at),
         {:ok, expiration, 0} <- parse_time(expires_at) do
      {:ok, session_id, expiration}
    else
      _invalid -> {:error, :invalid_event_payload}
    end
  end

  defp parse_payload(_payload), do: {:error, :invalid_event_payload}

  defp parse_id(id) when is_binary(id) and byte_size(id) == 36, do: Ecto.UUID.cast(id)
  defp parse_id(_id), do: :error

  defp parse_time(timestamp) when is_binary(timestamp), do: DateTime.from_iso8601(timestamp)
  defp parse_time(_timestamp), do: :error

  defp invalid(reason), do: Failure.error(:rabbitmq, :decode_session_revocation, reason)
end
