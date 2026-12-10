defmodule CoreWeb.ReportsAccess do
  @moduledoc "Private Reports authorization endpoint."

  use Plug.Router

  require Logger

  alias Core.Community

  plug Plug.RequestId
  plug :match
  plug :require_gateway
  plug :authenticate
  plug Plug.Parsers, parsers: [:json], json_decoder: Jason, length: 2_048
  plug :dispatch

  post "/internal/v1/groups/check-access" do
    case parse_request(conn.body_params) do
      {:ok, user_id, group_id} -> respond(conn, group_access(user_id, group_id))
      :error -> respond(conn, {:error, :invalid_request})
    end
  end

  match _ do
    send_resp(conn, 404, "")
  end

  defp require_gateway(conn, _opts) do
    gateway_ip = Application.fetch_env!(:core, __MODULE__)[:gateway_ip]

    if get_peer_data(conn).address == gateway_ip do
      conn
    else
      conn |> respond({:error, :not_found}) |> halt()
    end
  end

  defp authenticate(conn, _opts) do
    digest = Application.fetch_env!(:core, __MODULE__)[:credential_digest]

    with ["Bearer svc_" <> encoded] <- get_req_header(conn, "authorization"),
         {:ok, <<_::256>>} <- Base.url_decode64(encoded, padding: false),
         true <- Plug.Crypto.secure_compare(:crypto.hash(:sha256, "svc_" <> encoded), digest) do
      delete_req_header(conn, "authorization")
    else
      _ ->
        conn
        |> put_resp_header("www-authenticate", "Bearer")
        |> respond({:error, :unauthorized})
        |> halt()
    end
  end

  defp parse_request(%{"user_id" => user_id, "group_id" => group_id, "action" => "view_reports"})
       when is_binary(user_id) and byte_size(user_id) == 36 and is_binary(group_id) and
              byte_size(group_id) == 36 do
    with {:ok, user_id} <- Ecto.UUID.cast(user_id),
         {:ok, group_id} <- Ecto.UUID.cast(group_id) do
      {:ok, user_id, group_id}
    end
  end

  defp parse_request(_params), do: :error

  defp group_access(user_id, group_id) do
    case Community.get_group_for_member(group_id, user_id) do
      {:ok, _group, :admin} -> {:ok, true}
      {:ok, _group, _role} -> {:ok, false}
      {:error, :not_found} -> {:ok, false}
    end
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      Logger.error("Core could not check access for Reports", error_type: error.__struct__)
      {:error, :unavailable}
  end

  defp respond(conn, {:ok, allowed}), do: json(conn, 200, %{allowed: allowed})
  defp respond(conn, {:error, :invalid_request}), do: json(conn, 400, %{error: "invalid-request"})
  defp respond(conn, {:error, :unauthorized}), do: json(conn, 401, %{error: "unauthorized"})
  defp respond(conn, {:error, :not_found}), do: json(conn, 404, %{error: "not-found"})
  defp respond(conn, {:error, :unavailable}), do: json(conn, 503, %{error: "unavailable"})

  defp json(conn, status, response) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(response))
  end
end
