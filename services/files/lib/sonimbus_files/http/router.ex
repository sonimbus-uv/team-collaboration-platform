defmodule SonimbusFiles.Http.Router do
  use Plug.Router

  alias SonimbusFiles.{Auth.Identity, ChannelPermissions, Download, Upload}
  alias SonimbusFiles.Http.{MultipartUpload, Response}

  plug(:match)
  plug(:dispatch)

  get "/health" do
    conn |> put_resp_content_type("application/json") |> send_resp(200, ~s({"status":"ok"}))
  end

  post "/api/v1/channels/:channel_id/files" do
    with {:ok, %{user_id: user_id} = identity} <- authenticate(conn),
         {:ok, channel_id} <- resource_id(channel_id),
         :ok <- ChannelPermissions.authorize(user_id, channel_id, :upload_file),
         {:ok, upload, parsed_conn} <- MultipartUpload.parse(conn),
         {:ok, file_id} <- Upload.create(upload, channel_id, identity) do
      Response.uploaded(parsed_conn, file_id)
    else
      {:error, reason} -> Response.error(conn, reason)
    end
  end

  get "/api/v1/files/:file_id" do
    with {:ok, %{user_id: user_id}} <- authenticate(conn),
         {:ok, file_id} <- resource_id(file_id),
         {:ok, filename, contents} <- Download.fetch(file_id, user_id) do
      Response.download(conn, filename, contents)
    else
      {:error, reason} -> Response.error(conn, reason)
    end
  end

  match(_, do: Response.error(conn, :not_found))

  defp authenticate(conn) do
    case get_req_header(conn, "authorization") do
      [header] ->
        case String.split(header, " ", parts: 2) do
          [scheme, token] when token != "" ->
            if String.downcase(scheme) == "bearer",
              do: Identity.authenticate(token),
              else: {:error, :unauthorized}

          _invalid ->
            {:error, :unauthorized}
        end

      _missing_or_duplicate ->
        {:error, :unauthorized}
    end
  end

  defp resource_id(value) when byte_size(value) == 36 do
    case Ecto.UUID.cast(value) do
      {:ok, id} -> {:ok, id}
      :error -> {:error, :not_found}
    end
  end

  defp resource_id(_value), do: {:error, :not_found}
end
