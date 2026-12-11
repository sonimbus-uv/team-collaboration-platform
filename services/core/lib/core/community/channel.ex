defmodule Core.Community.Channel do
  @moduledoc """
  Canal de texto o de voz de un grupo (CU-13). El nombre es único por grupo
  entre canales no borrados (índice parcial, D-19) y `min_role` define quién
  lo ve y lo usa (D-17).
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Core.Community.Member

  @name_format ~r/\A[A-Za-zÀ-ÖØ-öø-ÿĀ-ſ0-9() -]+\z/u

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @timestamps_opts [type: :utc_datetime_usec]

  schema "channels" do
    belongs_to :group, Core.Community.Group
    field :name, :string
    field :description, :string
    field :type, Ecto.Enum, values: [:text, :voice]
    field :min_role, Ecto.Enum, values: Member.roles(), default: :member
    field :deleted_at, :utc_datetime_usec

    timestamps()
  end

  @doc "Nombre de 1–80 caracteres con letras latinas, números, espacios, guiones y paréntesis."
  def create_changeset(channel, attrs) do
    channel
    |> cast(attrs, [:name, :description, :type, :min_role])
    |> update_change(:name, &normalize_name/1)
    |> validate_required([:name, :type])
    |> validate_name()
    |> validate_length(:description, max: 500)
    |> check_constraint(:name, name: :channels_name_format)
    |> check_constraint(:description, name: :channels_description_length)
    |> unique_constraint(:name,
      name: :channels_group_id_name_active_index,
      message: "has already been taken"
    )
  end

  def update_changeset(channel, attrs) do
    channel
    |> cast(attrs, [:name, :description])
    |> update_change(:name, &normalize_name/1)
    |> validate_required([:name])
    |> validate_name()
    |> validate_length(:description, max: 500)
    |> check_constraint(:name, name: :channels_name_format)
    |> check_constraint(:description, name: :channels_description_length)
    |> unique_constraint(:name,
      name: :channels_group_id_name_active_index,
      message: "has already been taken"
    )
  end

  defp validate_name(changeset) do
    changeset
    |> validate_length(:name, min: 1, max: 80)
    |> validate_format(:name, @name_format,
      message: "must contain only Latin letters, digits, spaces, hyphens and parentheses"
    )
  end

  defp normalize_name(value) when is_binary(value),
    do: value |> String.trim() |> String.normalize(:nfc)

  defp normalize_name(value), do: value
end
