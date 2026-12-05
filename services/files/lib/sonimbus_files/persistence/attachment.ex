defmodule SonimbusFiles.Persistence.Attachment do
  use Ecto.Schema

  @schema_prefix "files"
  @primary_key {:id, :binary_id, autogenerate: true}
  @timestamps_opts [type: :utc_datetime_usec]
  schema "attachments" do
    field :channel_id, :binary_id
    field :uploader_id, :binary_id
    field :original_name, :string
    field :media_type, :string
    field :size_bytes, :integer
    field :object_key, :string
    field :status, Ecto.Enum, values: [:pending, :ready], default: :pending

    timestamps()
  end
end
