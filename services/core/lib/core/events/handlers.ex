defmodule Core.Events.Handlers do
  alias Core.{Profiles, Sessions}

  @reasons ~w(logout superseded expired refresh_reuse password_changed admin)
  @statuses ~w(active suspended deleted)

  def handle("session.revoked", payload) do
    with {:ok, session_id} <- uuid(payload["sid"]),
         {:ok, _account_id} <- uuid(payload["account_id"]),
         true <- payload["reason"] in @reasons || {:error, :invalid_payload},
         {:ok, _revoked_at} <- datetime(payload["revoked_at"]),
         {:ok, expires_at} <- datetime(payload["session_expires_at"]) do
      Sessions.revoke(session_id, DateTime.to_unix(expires_at))
      CoreWeb.Endpoint.broadcast("user_socket:#{session_id}", "disconnect", %{})
      :ok
    end
  end

  def handle("user.updated", payload) do
    with {:ok, user_id} <- uuid(payload["user_id"]),
         {:ok, display_name} <- display_name(payload["display_name"]),
         {:ok, avatar_id} <- avatar_id(payload["avatar_id"]),
         true <- payload["account_status"] in @statuses || {:error, :invalid_payload},
         {:ok, version} <- version(payload["version"]) do
      Profiles.apply_remote(%{
        user_id: user_id,
        display_name: display_name,
        avatar_id: avatar_id,
        account_status: String.to_existing_atom(payload["account_status"]),
        version: version
      })
    end
  end

  def handle(_type, _payload), do: {:error, :unknown_type}

  defp uuid(value) when is_binary(value) do
    case Ecto.UUID.cast(value) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, :invalid_payload}
    end
  end

  defp uuid(_value), do: {:error, :invalid_payload}

  defp datetime(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> {:ok, datetime}
      _ -> {:error, :invalid_payload}
    end
  end

  defp datetime(_value), do: {:error, :invalid_payload}

  defp display_name(value) when is_binary(value) do
    trimmed = String.trim(value)
    if String.length(trimmed) in 1..100, do: {:ok, trimmed}, else: {:error, :invalid_payload}
  end

  defp display_name(_value), do: {:error, :invalid_payload}

  defp avatar_id(nil), do: {:ok, nil}
  defp avatar_id(value) when is_binary(value) and value != "", do: {:ok, value}
  defp avatar_id(_value), do: {:error, :invalid_payload}

  defp version(value) when is_integer(value) and value >= 1, do: {:ok, value}
  defp version(_value), do: {:error, :invalid_payload}
end
