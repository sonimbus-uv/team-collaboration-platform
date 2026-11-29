defmodule CoreWeb.TaskJSON do
  alias Core.Projects.Task

  def task(%Task{} = task) do
    %{
      id: task.id,
      project_id: task.project_id,
      title: task.title,
      description: task.description,
      status: task.status,
      assignee_id: task.assignee_id,
      due_date: task.due_date,
      created_by: task.created_by,
      version: task.version,
      status_changed_at: task.status_changed_at,
      created_at: task.inserted_at,
      updated_at: task.updated_at
    }
  end
end
