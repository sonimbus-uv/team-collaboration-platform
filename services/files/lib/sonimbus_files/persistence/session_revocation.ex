defmodule SonimbusFiles.Persistence.SessionRevocation do
  @moduledoc false

  use Ecto.Schema

  @schema_prefix "files"
  @primary_key {:session_id, :binary_id, autogenerate: false}
  schema "session_revocations" do
    field :expires_at, :utc_datetime_usec
  end
end
