defmodule CoreWeb.ProjectController do
  use CoreWeb, :controller

  alias Core.Projects
  alias CoreWeb.ProjectJSON

  action_fallback CoreWeb.FallbackController

  def index(conn, %{"group_id" => group_id} = params) do
    with {:ok, projects} <-
           Projects.list_projects(group_id, conn.assigns.current_user_id, scope(params)) do
      json(conn, %{data: Enum.map(projects, &ProjectJSON.project/1)})
    end
  end

  defp scope(%{"status" => "trash"}), do: :trash
  defp scope(%{"status" => "finalized"}), do: :finalized
  defp scope(%{"archived" => value}) when value in ["true", true], do: :finalized
  defp scope(_params), do: :active

  def create(conn, %{"group_id" => group_id} = params) do
    with {:ok, project} <- Projects.create_project(group_id, conn.assigns.current_user_id, params) do
      conn
      |> put_status(:created)
      |> json(%{data: ProjectJSON.project(project)})
    end
  end

  def show(conn, %{"id" => id}) do
    with {:ok, project} <- Projects.get_project(id, conn.assigns.current_user_id) do
      json(conn, %{data: ProjectJSON.project(project)})
    end
  end

  def update(conn, %{"id" => id} = params) do
    with {:ok, project} <- Projects.update_project(id, conn.assigns.current_user_id, params) do
      json(conn, %{data: ProjectJSON.project(project)})
    end
  end

  def archive(conn, %{"id" => id} = params) do
    with {:ok, project} <- Projects.archive_project(id, conn.assigns.current_user_id, params) do
      json(conn, %{data: ProjectJSON.project(project)})
    end
  end

  def finalize(conn, %{"id" => id} = params) do
    with {:ok, project} <- Projects.finalize_project(id, conn.assigns.current_user_id, params) do
      json(conn, %{data: ProjectJSON.project(project)})
    end
  end

  def delete(conn, %{"id" => id}) do
    with {:ok, _project} <- Projects.delete_project(id, conn.assigns.current_user_id) do
      send_resp(conn, :no_content, "")
    end
  end

  def restore(conn, %{"id" => id} = params) do
    with {:ok, project} <- Projects.restore_project(id, conn.assigns.current_user_id, params) do
      json(conn, %{data: ProjectJSON.project(project)})
    end
  end
end
