defmodule SonimbusFiles.Attachments.Upload do
  @moduledoc false

  alias SonimbusFiles.Attachments.{FileFormat, PendingUploads}
  alias SonimbusFiles.Auth.{Identity, Revocations}
  alias SonimbusFiles.Failure
  alias SonimbusFiles.Integrations.Storage
  alias SonimbusFiles.Persistence.Attachments

  def max_file_bytes, do: config()[:max_file_bytes]

  def max_request_bytes, do: max_file_bytes() + config()[:multipart_overhead_bytes]

  def create(filename, temporary_path, channel_id, identity) do
    with :ok <- validate_filename(filename),
         {:ok, contents} <- read_contents(temporary_path),
         {:ok, media_type} <- FileFormat.media_type(filename, contents),
         :ok <- Revocations.ensure_active(identity.session_id),
         {:ok, pending} <-
           insert_pending(filename, media_type, contents, channel_id, identity.user_id) do
      complete_upload(pending, contents, identity)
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

  defp read_contents(temporary_path) do
    with {:ok, %File.Stat{size: file_size}} <- File.stat(temporary_path),
         :ok <- validate_size(file_size),
         {:ok, contents} <- File.read(temporary_path) do
      {:ok, contents}
    else
      {:error, reason} when reason in [:invalid_upload, :file_too_large] -> {:error, reason}
      {:error, reason} -> Failure.error(:filesystem, :read_temporary_upload, reason)
    end
  end

  defp validate_size(0), do: {:error, :invalid_upload}

  defp validate_size(file_size),
    do: if(file_size <= max_file_bytes(), do: :ok, else: {:error, :file_too_large})

  defp insert_pending(filename, media_type, contents, channel_id, user_id) do
    Attachments.insert_pending(%{
      channel_id: channel_id,
      uploader_id: user_id,
      original_name: filename,
      media_type: media_type,
      size_bytes: byte_size(contents),
      object_key: Ecto.UUID.generate()
    })
  end

  defp complete_upload(pending, contents, identity) do
    with :ok <- Storage.put(pending.object_key, contents, pending.media_type),
         :ok <- Identity.confirm(identity),
         {:ok, ready} <-
           Revocations.with_active_session(identity.session_id, fn ->
             Attachments.mark_ready(pending)
           end) do
      {:ok, ready.id}
    else
      {:error, :unauthorized} = failure ->
        discard_revoked_upload(pending)
        failure

      {:error, %Failure{} = failure} ->
        {:error, %{failure | attachment_id: pending.id}}

      {:error, _reason} = failure ->
        failure
    end
  end

  defp discard_revoked_upload(pending) do
    case PendingUploads.discard(pending) do
      {:ok, _attachment} -> :ok
      {:error, failure} -> Failure.log(failure, attachment_id: pending.id)
    end
  end
end
