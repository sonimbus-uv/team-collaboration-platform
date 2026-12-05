defmodule Core.Events.Inject do
  def build("session.revoked", opts) do
    now = DateTime.utc_now()
    expires_in = Keyword.get(opts, :expires_in, 900)

    {:ok,
     envelope("session.revoked", opts, now, %{
       "sid" => Keyword.get_lazy(opts, :sid, &Ecto.UUID.generate/0),
       "account_id" => Keyword.get_lazy(opts, :account_id, &Ecto.UUID.generate/0),
       "client_type" => "desktop",
       "reason" => Keyword.get(opts, :reason, "admin"),
       "revoked_at" => DateTime.to_iso8601(now),
       "session_expires_at" => now |> DateTime.add(expires_in, :second) |> DateTime.to_iso8601()
     })}
  end

  def build("user.updated", opts) do
    {:ok,
     envelope("user.updated", opts, DateTime.utc_now(), %{
       "user_id" => Keyword.get_lazy(opts, :user_id, &Ecto.UUID.generate/0),
       "display_name" => Keyword.get(opts, :display_name, "Injected user"),
       "avatar_id" => Keyword.get(opts, :avatar_id),
       "account_status" => Keyword.get(opts, :status, "active"),
       "version" => Keyword.get(opts, :version, 1)
     })}
  end

  def build(_type, _opts), do: {:error, :unknown_type}

  defp envelope(type, opts, now, payload) do
    %{
      "type" => type,
      "version" => 1,
      "event_id" => Keyword.get_lazy(opts, :event_id, &Ecto.UUID.generate/0),
      "occurred_at" => DateTime.to_iso8601(now),
      "correlation_id" => nil,
      "payload" => payload
    }
  end
end
