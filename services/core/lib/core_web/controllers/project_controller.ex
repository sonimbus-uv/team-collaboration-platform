defmodule CoreWeb.ProjectController do
  use CoreWeb, :controller

  alias Core.Projects
  alias CoreWeb.ProjectJSON

  action_fallback CoreWeb.FallbackController

  def index(conn, %{"group_id" => group_id} = params) do
    archived? = params["archived"] in ["true", true]

    with {:ok, projects} <-
           Projects.list_projects(group_id, conn.assigns.current_user_id, archived?) do
      json(conn, %{data: Enum.map(projects, &ProjectJSON.project/1)})
    end
  end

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
end
