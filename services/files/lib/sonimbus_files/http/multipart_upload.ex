defmodule SonimbusFiles.Http.MultipartUpload do
  @moduledoc "Parses a single file from a size-limited multipart request."

  alias Plug.Conn.Utils
  alias Plug.Parsers
  alias SonimbusFiles.Attachments.Upload
  alias SonimbusFiles.Failure

  def parse(conn) do
    with [content_type] <- Plug.Conn.get_req_header(conn, "content-type"),
         {:ok, "multipart", "form-data", %{"boundary" => boundary}}
         when boundary != "" <- Utils.content_type(content_type) do
      parse_body(conn)
    else
      _invalid -> {:error, :invalid_upload}
    end
  end

  def to_params([{"file", _headers, %Plug.Upload{} = upload}], conn),
    do: {:ok, %{"file" => upload}, conn}

  def to_params(_parts, conn), do: {:ok, %{}, conn}

  defp parse_body(conn) do
    options =
      Parsers.init(
        parsers: [:multipart],
        length: Upload.max_request_bytes(),
        multipart_to_params: {__MODULE__, :to_params, []},
        pass: []
      )

    parsed_conn = Parsers.call(conn, options)

    case parsed_conn.body_params do
      %{"file" => %Plug.Upload{} = upload} = params when map_size(params) == 1 ->
        {:ok, upload, parsed_conn}

      _invalid ->
        {:error, :invalid_upload}
    end
  rescue
    Parsers.RequestTooLargeError ->
      {:error, :file_too_large}

    exception in Plug.UploadError ->
      Failure.from_exception(
        :filesystem,
        :parse_multipart_upload,
        :temporary_upload_error,
        exception,
        __STACKTRACE__
      )

    _exception in [Parsers.BadEncodingError, Parsers.ParseError] ->
      {:error, :invalid_upload}
  end
end
