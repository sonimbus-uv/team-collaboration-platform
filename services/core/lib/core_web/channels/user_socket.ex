defmodule CoreWeb.UserSocket do
  @moduledoc """
  WebSocket de los clientes (RealtimeService). La conexión exige el access
  JWT de Auth, verificado con `Core.AccessToken`:

  - preferido: `authToken` del cliente de Phoenix, que viaja en
    `Sec-WebSocket-Protocol` y no en la URL;
  - alternativa: parámetro `token`, filtrado de los registros.

  El token se verifica al conectar; cada canal se cierra cuando vence su
  `exp` (`CoreWeb.MessageChannel`) y el cliente debe reconectar con un token
  nuevo.
  """
  use Phoenix.Socket
  defoverridable init: 1

  alias Core.{AccessToken, Sessions}

  channel "channel:*", CoreWeb.MessageChannel
  channel "user:*", CoreWeb.UserChannel
  channel "voice:*", CoreWeb.VoiceChannel

  @impl true
  def connect(params, socket, connect_info) do
    token = connect_info[:auth_token] || params["token"]

    with token when is_binary(token) <- token,
         {:ok, claims} <- AccessToken.verify(token),
         :ok <- Sessions.authorize(claims) do
      {:ok,
       socket
       |> assign(:current_user_id, claims.user_id)
       |> assign(:session_id, claims.session_id)
       |> assign(:token_expires_at, claims.expires_at)}
    else
      _ -> {:error, :unauthorized}
    end
  end

  @impl Phoenix.Socket.Transport
  def init(state) do
    {:ok, {_transport_state, socket} = initialized} = super(state)

    claims = %{
      session_id: socket.assigns.session_id,
      user_id: socket.assigns.current_user_id,
      expires_at: socket.assigns.token_expires_at
    }

    case Sessions.watch_socket(claims, socket.transport_pid) do
      :ok -> :ok
      {:error, :unavailable} -> send(socket.transport_pid, :socket_drain)
    end

    {:ok, initialized}
  end

  # Permite desconectar las conexiones de una sesión con
  # CoreWeb.Endpoint.broadcast("user_socket:" <> session_id, "disconnect", %{}).
  @impl true
  def id(socket), do: "user_socket:#{socket.assigns.session_id}"
end
