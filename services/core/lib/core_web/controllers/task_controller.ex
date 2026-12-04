defmodule CoreWeb.TaskController do
  use CoreWeb, :controller

  alias Core.Tasks
  alias CoreWeb.TaskJSON

  action_fallback CoreWeb.FallbackController

  def index(conn, %{"project_id" => project_id}) do
    with {:ok, tasks} <- Tasks.list_tasks(project_id, conn.assigns.current_user_id) do
      json(conn, %{data: Enum.map(tasks, &TaskJSON.task/1)})
    end
  end

  def create(conn, %{"project_id" => project_id} = params) do
    with {:ok, task} <- Tasks.create_task(project_id, conn.assigns.current_user_id, params) do
      conn
      |> put_status(:created)
      |> json(%{data: TaskJSON.task(task)})
    end
  end

  def show(conn, %{"id" => id}) do
    with {:ok, task} <- Tasks.get_task(id, conn.assigns.current_user_id) do
      json(conn, %{data: TaskJSON.task(task)})
    end
  end

  def update(conn, %{"id" => id} = params) do
    with {:ok, task} <- Tasks.update_task(id, conn.assigns.current_user_id, params) do
      json(conn, %{data: TaskJSON.task(task)})
    end
  end

  def delete(conn, %{"id" => id}) do
    with :ok <- Tasks.delete_task(id, conn.assigns.current_user_id) do
      send_resp(conn, :no_content, "")
    end
  end

  def assign(conn, %{"id" => id} = params) do
    with {:ok, task} <- Tasks.assign_task(id, conn.assigns.current_user_id, params) do
      json(conn, %{data: TaskJSON.task(task)})
    end
  end

  def status(conn, %{"id" => id} = params) do
    with {:ok, task} <- Tasks.change_status(id, conn.assigns.current_user_id, params) do
      json(conn, %{data: TaskJSON.task(task)})
    end
  end
end
