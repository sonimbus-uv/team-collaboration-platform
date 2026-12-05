defmodule CoreWeb.SharedAttachmentController do
  use CoreWeb, :controller

  alias Core.Messaging.SharedAttachments
  alias CoreWeb.Problem

  action_fallback CoreWeb.FallbackController

  def index(conn, %{"group_id" => group_id} = params) do
    case SharedAttachments.list(group_id, conn.assigns.current_user_id, params) do
      {:ok, page} ->
        json(conn, page)

      {:error, :invalid_attachment_filters} ->
        Problem.send_problem(conn, 422, "validation-error", "Invalid attachment filters")

      {:error, _reason} = failure ->
        failure
    end
  end
end
