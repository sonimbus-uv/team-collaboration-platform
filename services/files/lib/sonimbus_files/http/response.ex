defmodule SonimbusFiles.Http.Response do
  @moduledoc "Renders Files HTTP responses and logs failures with request context."

  import Plug.Conn

  alias SonimbusFiles.Failure

  @errors %{
    unauthorized: {401, "unauthorized", "An active session is required."},
    forbidden: {403, "forbidden", "The requested action is forbidden."},
    invalid_upload: {400, "invalid-upload", "A valid multipart file is required."},
    file_too_large: {413, "file-too-large", "The file exceeds the size limit."},
    unsupported_file: {415, "unsupported-file", "The file type is not supported."},
    not_found: {404, "not-found", "The requested resource is unavailable."},
    unavailable: {503, "service-unavailable", "The operation is temporarily unavailable."}
  }

  def uploaded(conn, file_id),
    do: json(conn, 201, %{data: %{file_id: file_id}}, "application/json")

  def download(conn, filename, contents) do
    encoded_filename = URI.encode(filename, &URI.char_unreserved?/1)

    conn
    |> put_resp_header("content-type", "application/octet-stream")
    |> put_resp_header("content-disposition", "attachment; filename*=UTF-8''" <> encoded_filename)
    |> put_resp_header("x-content-type-options", "nosniff")
    |> put_resp_header("cache-control", "no-store")
    |> send_resp(200, contents)
  end

  def error(conn, %Failure{} = failure) do
    Failure.log(failure)
    error(conn, :unavailable)
  end

  def error(conn, reason) do
    {status, type, title} = Map.fetch!(@errors, reason)
    problem = %{status: status, type: "/problems/" <> type, title: title}

    conn =
      if status == 401 do
        put_resp_header(conn, "www-authenticate", "Bearer")
      else
        conn
      end

    json(conn, status, problem, "application/problem+json")
  end

  defp json(conn, status, data, content_type) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type(content_type)
    |> send_resp(status, Jason.encode!(data))
  end
end
