defmodule Core.Projects do
  import Ecto.Query

  alias Core.Authorization
  alias Core.Community
  alias Core.Community.{Group, Member}
  alias Core.Projects.{Project, Task}
  alias Core.{Repo, TaskReporting}

  def list_projects(group_id, user_id, archived? \\ false) do
    with {:ok, group, _role} <- Community.get_group_for_member(group_id, user_id) do
      query =
        if archived? do
          from p in Project,
            where: p.group_id == ^group.id and not is_nil(p.archived_at),
            order_by: [desc: p.archived_at, asc: p.id]
        else
          from p in Project,
            where: p.group_id == ^group.id and is_nil(p.archived_at),
            order_by: [asc: p.name, asc: p.id]
        end

      {:ok, Repo.all(query)}
    end
  end

  def create_project(group_id, user_id, attrs) do
    with {:ok, group, role} <- Community.get_group_for_member(group_id, user_id),
         :ok <- Authorization.authorize(group.id, role, :manage_projects),
         :ok <- require_writable_group(group) do
      %Project{group_id: group.id}
      |> Project.create_changeset(
        Map.take(attrs, ["name", "description", "target_date"]),
        user_id
      )
      |> Repo.insert()
    end
  end

  def get_project(project_id, user_id) do
    with {:ok, project, _group, _role} <- fetch_for_member(project_id, user_id) do
      {:ok, project}
    end
  end

  def update_project(project_id, user_id, attrs) do
    with {:ok, project, group, role} <- fetch_for_member(project_id, user_id),
         :ok <- Authorization.authorize(group.id, role, :manage_projects),
         :ok <- require_writable_group(group),
         :ok <- require_active(project) do
      project
      |> Project.update_changeset(Map.take(attrs, ["name", "description", "target_date"]))
      |> Repo.update()
    end
  end

  def archive_project(project_id, user_id, attrs) do
    with {:ok, _project, group, _role} <- fetch_for_member(project_id, user_id) do
      TaskReporting.transact(group.id, fn stream ->
        with {:ok, project, current_group, role} <- fetch_for_member(project_id, user_id),
             :ok <- Authorization.authorize(current_group.id, role, :manage_projects),
             :ok <- require_writable_group(current_group),
             :ok <- require_active(project),
             :ok <- confirm_open_tasks(project, attrs) do
          archive_with_tasks(project, stream, user_id)
        end
      end)
    end
  end

  defp archive_with_tasks(project, stream, actor_id) do
    archived_at = TaskReporting.next_event_at(stream)

    with {:ok, archived} <-
           project |> Ecto.Changeset.change(archived_at: archived_at) |> Repo.update(),
         {_count, tasks} <-
           Repo.update_all(
             from(task in Task, where: task.project_id == ^project.id, select: task),
             set: [updated_at: archived_at],
             inc: [version: 1]
           ),
         :ok <- TaskReporting.record(stream, tasks, actor_id, :archived, archived_at) do
      {:ok, archived}
    end
  end

  defp confirm_open_tasks(project, attrs) do
    open =
      Repo.aggregate(
        from(t in Task, where: t.project_id == ^project.id and t.status != :done),
        :count
      )

    if open == 0 or attrs["confirm"] == true, do: :ok, else: {:error, {:open_tasks, open}}
  end

  def fetch_for_member(project_id, user_id) do
    with {:ok, project_id} <- Ecto.UUID.cast(project_id),
         {%Project{} = project, %Group{} = group, role} <-
           from(p in Project,
             join: g in Group,
             on: g.id == p.group_id,
             join: m in Member,
             on: m.group_id == g.id and m.user_id == ^user_id,
             where: p.id == ^project_id and is_nil(g.deleted_at),
             select: {p, g, m.role}
           )
           |> Repo.one() do
      {:ok, project, group, role}
    else
      _ -> {:error, :not_found}
    end
  end

  defp require_writable_group(%Group{archived_at: nil}), do: :ok
  defp require_writable_group(%Group{}), do: {:error, :group_archived}

  defp require_active(%Project{archived_at: nil}), do: :ok
  defp require_active(%Project{}), do: {:error, :project_archived}
end
