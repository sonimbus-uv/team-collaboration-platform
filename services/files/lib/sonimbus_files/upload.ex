defmodule SonimbusFiles.Upload do
  require Logger

  alias SonimbusFiles.{Attachment, FileFormat, Repo, Storage}
  alias SonimbusFiles.Auth.{Identity, Revocations}

  def max_file_bytes, do: config()[:max_file_bytes]

  def max_request_bytes, do: max_file_bytes() + config()[:multipart_overhead_bytes]

  def create(%Plug.Upload{filename: filename, path: path}, channel_id, identity) do
    with :ok <- validate_filename(filename),
         {:ok, contents} <- read_contents(path),
         {:ok, media_type} <- FileFormat.media_type(filename, contents),
         :ok <- Revocations.ensure_active(identity.session_id) do
      metadata = %Attachment{
        channel_id: channel_id,
        uploader_id: identity.user_id,
        original_name: filename,
        media_type: media_type,
        size_bytes: byte_size(contents),
        object_key: Ecto.UUID.generate()
      }

      persist(metadata, contents, identity)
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

  defp persist(metadata, contents, identity) do
    with {:ok, pending} <- Repo.insert(metadata) do
      complete_upload(pending, contents, identity)
    else
      {:error, changeset} ->
        Logger.warning(
          "Files could not insert the pending attachment: #{inspect(Keyword.keys(changeset.errors))}"
        )

        {:error, :unavailable}
    end
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      Logger.warning("Files could not persist the attachment: #{inspect(error.__struct__)}")
      {:error, :unavailable}
  end

  defp complete_upload(pending, contents, identity) do
    with :ok <- Storage.put(pending.object_key, contents, pending.media_type),
         :ok <- Identity.confirm(identity),
         {:ok, ready} <- Revocations.mark_ready(pending, identity.session_id) do
      {:ok, ready.id}
    else
      {:error, :unauthorized} ->
        discard_revoked_upload(pending)
        {:error, :unauthorized}

      {:error, reason} ->
        Logger.warning("Files could not complete the pending upload: #{inspect(reason)}")
        {:error, :unavailable}
    end
  end

  defp discard_revoked_upload(pending) do
    with :ok <- Storage.delete(pending.object_key),
         {:ok, _attachment} <- Repo.delete(pending) do
      :ok
    else
      {:error, reason} ->
        Logger.warning("Files could not discard a revoked upload: #{inspect(reason)}")
    end
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      Logger.warning("Files could not discard a revoked upload: #{inspect(error.__struct__)}")
  end
end
