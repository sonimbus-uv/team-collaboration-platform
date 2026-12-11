defmodule CoreWeb.ProjectJSON do
  alias Core.Projects.Project

  def project(%Project{} = project) do
    %{
      id: project.id,
      group_id: project.group_id,
      name: project.name,
      description: project.description,
      target_date: project.target_date,
      created_by: project.created_by,
      archived_at: project.archived_at,
      finalized_at: project.archived_at,
      deleted_at: project.deleted_at,
      created_at: project.inserted_at
    }
  end
end
