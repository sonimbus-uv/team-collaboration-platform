defmodule Core.Messaging.SharedAttachments do
  use Ecto.Schema
  import Ecto.Query, only: [from: 2]

  alias Core.{Community, Messaging, Profiles, Repo}

  @page_size 30

  @primary_key {:id, :binary_id, autogenerate: true}
  schema "shared_attachments" do
    field :file_id, :binary_id
    field :message_id, :binary_id
    field :group_id, :binary_id
    field :channel_id, :binary_id
    field :author_id, :binary_id
    field :filename, :string
    field :media_type, :string
    field :size_bytes, :integer
    field :shared_at, :utc_datetime_usec
  end

  def register(_message, nil), do: :ok

  def register(message, details) do
    attributes =
      message
      |> Map.take([:file_id, :message_id, :group_id, :channel_id, :author_id, :shared_at])
      |> Map.merge(%{
        filename: details.filename,
        media_type: details.media_type,
        size_bytes: details.size_bytes
      })

    %__MODULE__{}
    |> struct!(attributes)
    |> Repo.insert(on_conflict: :nothing, conflict_target: [:message_id, :file_id])
    |> case do
      {:ok, _record} -> :ok
      {:error, _changeset} -> {:error, :unavailable}
    end
  rescue
    _error in [DBConnection.ConnectionError, Postgrex.Error] -> {:error, :unavailable}
  end

  def list(group_id, user_id, params) do
    with {:ok, channels} <- Community.list_channels(group_id, user_id),
         {:ok, filters} <- filters(params),
         {:ok, cursor} <- cursor(group_id, params["before"]) do
      channel_ids = for %{type: :text, id: id} <- channels, do: id

      candidates =
        group_id
        |> candidates_query(channel_ids, filters)
        |> before_cursor(cursor)
        |> Repo.all()

      {page, remaining} = Enum.split(candidates, @page_size)

      with {:ok, visible} <- visible_attachments(page) do
        cursor = if remaining != [], do: List.last(page).id
        names = Profiles.display_names(Enum.map(visible, & &1.author_id))
        data = Enum.map(visible, &Map.put(&1, :author_name, names[&1.author_id]))
        {:ok, %{data: data, next_cursor: cursor}}
      end
    end
  rescue
    _error in [DBConnection.ConnectionError, Postgrex.Error] -> {:error, :unavailable}
  end

  defp candidates_query(group_id, channel_ids, filters) do
    %{
      channel_id: channel_id,
      media_type: media_type,
      filename: filename,
      from: from_date,
      until: until_date
    } =
      filters

    from attachment in __MODULE__,
      where:
        attachment.group_id == ^group_id and attachment.channel_id in ^channel_ids and
          (^is_nil(channel_id) or attachment.channel_id == ^(channel_id || group_id)) and
          (^is_nil(media_type) or attachment.media_type == ^(media_type || "")) and
          fragment("strpos(lower(?), lower(?)) > 0", attachment.filename, ^filename) and
          attachment.shared_at >= ^from_date and attachment.shared_at < ^until_date,
      order_by: [desc: attachment.shared_at, desc: attachment.id],
      limit: ^(@page_size + 1)
  end

  defp before_cursor(query, nil), do: query

  defp before_cursor(query, cursor) do
    from attachment in query,
      where:
        attachment.shared_at < ^cursor.shared_at or
          (attachment.shared_at == ^cursor.shared_at and attachment.id < ^cursor.id)
  end

  defp cursor(_group_id, nil), do: {:ok, nil}

  defp cursor(group_id, id) do
    with {:ok, id} <- uuid(id),
         %__MODULE__{group_id: ^group_id} = record <- Repo.get(__MODULE__, id) do
      {:ok, record}
    else
      _invalid -> {:error, :invalid_attachment_filters}
    end
  end

  defp filters(params) do
    with {:ok, channel_id} <- optional_uuid(params["channel_id"]),
         {:ok, from_date} <- date(params["from"], ~D[1970-01-01]),
         {:ok, to_date} <- date(params["to"], ~D[9998-12-31]),
         true <- Date.compare(from_date, to_date) != :gt,
         media_type = params["media_type"],
         true <- is_nil(media_type) or (is_binary(media_type) and byte_size(media_type) <= 120),
         filename = params["filename"] || "",
         true <- is_binary(filename) and byte_size(filename) <= 255 do
      {:ok,
       %{
         channel_id: channel_id,
         media_type: media_type,
         filename: filename,
         from: DateTime.new!(from_date, ~T[00:00:00.000000]),
         until: DateTime.new!(Date.add(to_date, 1), ~T[00:00:00.000000])
       }}
    else
      _invalid -> {:error, :invalid_attachment_filters}
    end
  end

  defp optional_uuid(nil), do: {:ok, nil}
  defp optional_uuid(id), do: uuid(id)
  defp uuid(id) when is_binary(id) and byte_size(id) == 36, do: Ecto.UUID.cast(id)
  defp uuid(_invalid), do: :error

  defp date(nil, fallback), do: {:ok, fallback}

  defp date(value, _fallback) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, %Date{year: year} = day} when year in 1970..9998 -> {:ok, day}
      _invalid -> :error
    end
  end

  defp date(_invalid, _fallback), do: :error

  defp visible_attachments(candidates) do
    Enum.reduce_while(candidates, [], fn candidate, visible ->
      case Messaging.attachment_visible?(
             candidate.channel_id,
             candidate.message_id,
             candidate.file_id
           ) do
        {:ok, true} -> {:cont, [attachment_data(candidate) | visible]}
        {:ok, false} -> {:cont, visible}
        {:error, _reason} = failure -> {:halt, failure}
      end
    end)
    |> case do
      {:error, _reason} = failure -> failure
      visible -> {:ok, Enum.reverse(visible)}
    end
  end

  defp attachment_data(candidate) do
    Map.take(candidate, [
      :file_id,
      :message_id,
      :channel_id,
      :author_id,
      :filename,
      :media_type,
      :size_bytes,
      :shared_at
    ])
  end
end
