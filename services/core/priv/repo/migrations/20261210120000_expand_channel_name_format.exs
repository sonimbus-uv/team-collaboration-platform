defmodule Core.Repo.Migrations.ExpandChannelNameFormat do
  use Ecto.Migration

  def up do
    drop constraint(:channels, :channels_name_format)

    create constraint(:channels, :channels_name_format,
             check:
               "char_length(name) BETWEEN 1 AND 80 AND name COLLATE \"C\" ~ '^[A-Za-zÀ-ÖØ-öø-ÿĀ-ſ0-9() -]+$'"
           )
  end

  def down do
    drop constraint(:channels, :channels_name_format)

    create constraint(:channels, :channels_name_format,
             check: "char_length(name) BETWEEN 1 AND 80 AND name ~ '^[a-z0-9-]+$'"
           )
  end
end
