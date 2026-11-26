defmodule SonimbusFiles.Http.MultipartUpload do
  alias Plug.Parsers
  alias SonimbusFiles.Upload

  def parse(conn) do
    with [content_type] <- Plug.Conn.get_req_header(conn, "content-type"),
         {:ok, "multipart", "form-data", %{"boundary" => boundary}}
         when boundary != "" <- Plug.Conn.Utils.content_type(content_type) do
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
    Parsers.RequestTooLargeError -> {:error, :file_too_large}
    Plug.UploadError -> {:error, :unavailable}
    _exception in [Parsers.BadEncodingError, Parsers.ParseError] -> {:error, :invalid_upload}
  end
end
