defmodule SonimbusFiles.Http.AttachmentRouter do
  @moduledoc "Handles internal attachment validation requests from the gateway."

  use Plug.Router

  alias SonimbusFiles.Attachments.AttachmentLookup
  alias SonimbusFiles.Http.Response

  plug(Plug.RequestId)
  plug(:match)
  plug(:dispatch)

  get "/internal/v1/files/:file_id/attachment" do
    config = Application.fetch_env!(:sonimbus_files, __MODULE__)

    cond do
      get_peer_data(conn).address != config.gateway_ip ->
        Response.error(conn, :not_found)

      not authorized?(conn, config.token_digest) ->
        Response.error(conn, :unauthorized)

      true ->
        validate_attachment(fetch_query_params(conn), file_id)
    end
  end

  match(_, do: Response.error(conn, :not_found))

  defp authorized?(conn, digest) do
    with ["Bearer svc_" <> encoded] <- get_req_header(conn, "authorization"),
         {:ok, <<_::256>>} <- Base.url_decode64(encoded, padding: false) do
      Plug.Crypto.secure_compare(:crypto.hash(:sha256, "svc_" <> encoded), digest)
    else
      _invalid -> false
    end
  end

  defp validate_attachment(conn, file_id) do
    with %{"channel_id" => channel_id, "author_id" => author_id} <- conn.query_params,
         {:ok, file_id} <- cast_id(file_id),
         {:ok, channel_id} <- cast_id(channel_id),
         {:ok, author_id} <- cast_id(author_id),
         {:ok, data} <- AttachmentLookup.check_for_message(file_id, channel_id, author_id) do
      conn
      |> put_resp_header("cache-control", "no-store")
      |> put_resp_content_type("application/json")
      |> send_resp(200, Jason.encode!(%{data: data}))
    else
      {:error, reason} -> Response.error(conn, reason)
      _invalid -> Response.error(conn, :not_found)
    end
  end

  defp cast_id(id) when is_binary(id) and byte_size(id) == 36, do: Ecto.UUID.cast(id)
  defp cast_id(_invalid), do: :error
end
