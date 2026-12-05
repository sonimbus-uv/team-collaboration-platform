defmodule CoreWeb.ChannelAccessRouter do
  use Plug.Router

  alias Core.Community
  alias CoreWeb.Problem

  plug :match
  plug :dispatch

  get "/internal/v1/channels/:channel_id/access" do
    config = Application.fetch_env!(:core, __MODULE__)
    conn = put_resp_header(conn, "cache-control", "no-store")

    cond do
      get_peer_data(conn).address != config.gateway_ip ->
        Problem.send_problem(conn, 404, "not-found", "Not found")

      not authorized?(conn, config.token_digest) ->
        conn
        |> put_resp_header("www-authenticate", "Bearer")
        |> Problem.send_problem(401, "unauthorized", "Unauthorized")

      true ->
        check_access(fetch_query_params(conn), channel_id)
    end
  end

  match(_, do: Problem.send_problem(conn, 404, "not-found", "Not found"))

  defp authorized?(conn, digest) do
    with ["Bearer svc_" <> encoded] <- get_req_header(conn, "authorization"),
         {:ok, <<_::256>>} <- Base.url_decode64(encoded, padding: false) do
      Plug.Crypto.secure_compare(:crypto.hash(:sha256, "svc_" <> encoded), digest)
    else
      _ -> false
    end
  end

  defp check_access(conn, channel_id) do
    with {:ok, channel_id} <- Ecto.UUID.cast(channel_id),
         %{"user_id" => user_id, "action" => action} <- conn.query_params,
         {:ok, user_id} <- Ecto.UUID.cast(user_id),
         true <- action in ["read", "write"] do
      decision = channel_access(channel_id, user_id, action)

      conn
      |> put_resp_content_type("application/json")
      |> send_resp(200, Jason.encode_to_iodata!(%{data: decision}))
    else
      _ -> Problem.send_problem(conn, 422, "validation-error", "Invalid access request")
    end
  rescue
    _error in [DBConnection.ConnectionError, Postgrex.Error] ->
      conn
      |> put_resp_header("retry-after", "1")
      |> Problem.send_problem(503, "access-unavailable", "Channel access unavailable")
  end

  defp channel_access(channel_id, user_id, action) do
    case Community.get_channel_for_member(channel_id, user_id) do
      {:ok, %{type: :text}, group, role} when action == "read" or is_nil(group.archived_at) ->
        %{allowed: true, group_id: group.id, role: role}

      _ ->
        %{allowed: false}
    end
  end
end
