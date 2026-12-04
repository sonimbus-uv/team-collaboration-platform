defmodule Core.Events.Envelope do
  @max_bytes 8_192
  @types ["session.revoked", "user.updated"]

  def types, do: @types

  def decode(body) when is_binary(body) and byte_size(body) <= @max_bytes do
    case Jason.decode(body) do
      {:ok, map} when is_map(map) -> parse(map)
      _ -> {:error, :invalid_envelope}
    end
  end

  def decode(_body), do: {:error, :invalid_envelope}

  defp parse(%{"type" => type}) when is_binary(type) and type not in @types,
    do: {:error, :unknown_type}

  defp parse(%{
         "type" => type,
         "version" => 1,
         "event_id" => event_id,
         "occurred_at" => occurred_at,
         "payload" => payload
       })
       when type in @types and is_map(payload) and is_binary(event_id) and is_binary(occurred_at) do
    with {:ok, event_id} <- Ecto.UUID.cast(event_id),
         {:ok, occurred_at, _offset} <- DateTime.from_iso8601(occurred_at) do
      {:ok,
       %{type: type, version: 1, event_id: event_id, occurred_at: occurred_at, payload: payload}}
    else
      _ -> {:error, :invalid_envelope}
    end
  end

  defp parse(_map), do: {:error, :invalid_envelope}
end
