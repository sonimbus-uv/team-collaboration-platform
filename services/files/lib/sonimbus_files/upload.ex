defmodule SonimbusFiles.Upload do
  alias SonimbusFiles.{Attachment, FileFormat, Repo, Storage}

  def max_file_bytes, do: config()[:max_file_bytes]

  def max_request_bytes, do: max_file_bytes() + config()[:multipart_overhead_bytes]

  def create(%Plug.Upload{filename: filename, path: path}, channel_id, user_id) do
    with :ok <- validate_filename(filename),
         {:ok, contents} <- read_contents(path),
         {:ok, media_type} <- FileFormat.media_type(filename, contents) do
      metadata = %Attachment{
        channel_id: channel_id,
        uploader_id: user_id,
        original_name: filename,
        media_type: media_type,
        size_bytes: byte_size(contents),
        object_key: Ecto.UUID.generate()
      }

      persist(metadata, contents)
    end
  end

  defp config, do: Application.fetch_env!(:sonimbus_files, __MODULE__)

  defp validate_filename(filename) do
    if byte_size(filename) in 1..255 and String.valid?(filename) and
         not Regex.match?(~r{[\\/\x00-\x1F\x7F]}, filename) do
      :ok
    else
      {:error, :invalid_upload}
    end
  end

  defp read_contents(path) do
    with {:ok, %File.Stat{size: size}} <- File.stat(path),
         :ok <- validate_size(size),
         {:ok, contents} <- File.read(path) do
      {:ok, contents}
    else
      {:error, reason} when reason in [:invalid_upload, :file_too_large] -> {:error, reason}
      {:error, _reason} -> {:error, :unavailable}
    end
  end

  defp validate_size(0), do: {:error, :invalid_upload}

  defp validate_size(size),
    do: if(size <= max_file_bytes(), do: :ok, else: {:error, :file_too_large})

  defp persist(metadata, contents) do
    with {:ok, pending} <- Repo.insert(metadata),
         :ok <- Storage.put(pending.object_key, contents, pending.media_type),
         {:ok, ready} <- pending |> Ecto.Changeset.change(status: :ready) |> Repo.update() do
      {:ok, ready.id}
    else
      {:error, _reason} -> {:error, :unavailable}
    end
  rescue
    DBConnection.ConnectionError -> {:error, :unavailable}
  end
end
