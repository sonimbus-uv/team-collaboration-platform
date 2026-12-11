defmodule Core.Repo.Migrations.AllowPermanentInvitations do
  use Ecto.Migration

  def up do
    execute(
      "ALTER TABLE invitations ALTER COLUMN expires_at DROP NOT NULL, " <>
        "ALTER COLUMN expires_at DROP DEFAULT"
    )
  end

  def down do
    execute(
      "UPDATE invitations SET expires_at = created_at + interval '7 days' WHERE expires_at IS NULL"
    )

    execute(
      "ALTER TABLE invitations ALTER COLUMN expires_at SET NOT NULL, " <>
        "ALTER COLUMN expires_at SET DEFAULT (now() + interval '7 days')"
    )
  end
end
