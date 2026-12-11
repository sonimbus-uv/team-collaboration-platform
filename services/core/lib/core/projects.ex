defmodule Core.Projects do
  import Ecto.Query

  alias Core.Authorization
  alias Core.Community
  alias Core.Community.{Group, Member}
  alias Core.Projects.{Project, Task}
  alias Core.{Repo, TaskReporting}

  def list_projects(group_id, user_id, scope \\ :active) do
    with {:ok, group, role} <- Community.get_group_for_member(group_id, user_id),
         :ok <- authorize_listing(group, role, scope) do
      query = from project in Project, where: project.group_id == ^group.id
      {:ok, query |> projects_in(scope) |> Repo.all()}
    end
  end

  defp projects_in(query, :active) do
    from p in query,
      where: is_nil(p.deleted_at) and is_nil(p.archived_at),
      order_by: [asc: p.name, asc: p.id]
  end

  defp projects_in(query, :finalized) do
    from p in query,
      where: is_nil(p.deleted_at) and not is_nil(p.archived_at),
      order_by: [desc: p.archived_at, asc: p.id]
  end

  defp projects_in(query, :trash) do
    from p in query,
      where: not is_nil(p.deleted_at),
      order_by: [desc: p.deleted_at, asc: p.id]
  end

  defp authorize_listing(group, role, :trash),
    do: Authorization.authorize(group.id, role, :manage_projects)

  defp authorize_listing(_group, _role, _scope), do: :ok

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
    change_project(project_id, user_id, :visible, fn project, _stream ->
      with :ok <- require_active(project) do
        project
        |> Project.update_changeset(Map.take(attrs, ["name", "description", "target_date"]))
        |> Repo.update()
      end
    end)
  end

  def archive_project(project_id, user_id, attrs) do
    finalize_project(project_id, user_id, attrs)
  end

  def finalize_project(project_id, user_id, attrs) do
    change_project(project_id, user_id, :visible, fn project, stream ->
      with :ok <- require_active(project),
           :ok <- confirm_open_tasks(project, attrs) do
        update_lifecycle(project, stream, :archived, user_id)
      end
    end)
  end

  def delete_project(project_id, user_id) do
    change_project(project_id, user_id, :visible, fn project, stream ->
      update_lifecycle(project, stream, :deleted, user_id)
    end)
  end

  def restore_project(project_id, user_id, attrs) do
    change_project(project_id, user_id, :trash, fn project, stream ->
      changeset =
        project
        |> Project.update_changeset(Map.take(attrs, ["name"]))
        |> Ecto.Changeset.change(deleted_at: nil, archived_at: nil, target_date: nil)

      save_lifecycle(changeset, stream, :restored, user_id)
    end)
  end

  def finalize_due_projects(date, limit) do
    Repo.all(
      from p in Project,
        join: group in Group,
        on: group.id == p.group_id,
        where: is_nil(group.deleted_at) and is_nil(group.archived_at),
        where: is_nil(p.archived_at) and is_nil(p.deleted_at) and p.target_date < ^date,
        order_by: [asc: p.target_date, asc: p.id],
        limit: ^limit
    )
    |> Enum.map(fn project -> {project.id, finalize_if_due(project, date)} end)
  end

  defp finalize_if_due(project, date) do
    TaskReporting.transact(project.group_id, fn stream ->
      with %Group{archived_at: nil} <- Repo.get(Group, project.group_id),
           %Project{archived_at: nil, deleted_at: nil, target_date: %Date{} = target_date} =
             current <-
             Repo.get(Project, project.id),
           :lt <- Date.compare(target_date, date) do
        update_lifecycle(current, stream, :archived, current.created_by)
      else
        _ -> {:ok, :skipped}
      end
    end)
  end

  defp change_project(project_id, user_id, scope, change) do
    with {:ok, _project, group, role} <- fetch_for_member(project_id, user_id, scope),
         :ok <- Authorization.authorize(group.id, role, :manage_projects) do
      TaskReporting.transact(group.id, fn stream ->
        with {:ok, project, current_group, role} <- fetch_for_member(project_id, user_id, scope),
             :ok <- Authorization.authorize(current_group.id, role, :manage_projects),
             :ok <- require_writable_group(current_group) do
          change.(project, stream)
        end
      end)
    end
  end

  defp update_lifecycle(project, stream, operation, actor_id) do
    field = if operation == :deleted, do: :deleted_at, else: :archived_at
    timestamp = TaskReporting.next_event_at(stream)
    changeset = Ecto.Changeset.change(project, [{field, timestamp}])
    save_lifecycle(changeset, stream, operation, actor_id)
  end

  defp save_lifecycle(changeset, stream, operation, actor_id) do
    with {:ok, project} <- Repo.update(changeset),
         :ok <- record_lifecycle(project, stream, operation, actor_id) do
      {:ok, project}
    end
  end

  defp record_lifecycle(%Project{archived_at: archived_at}, _stream, :deleted, _actor_id)
       when not is_nil(archived_at),
       do: :ok

  defp record_lifecycle(project, stream, operation, actor_id) do
    timestamp = project.deleted_at || project.archived_at || TaskReporting.next_event_at(stream)

    {_count, tasks} =
      Repo.update_all(
        from(task in Task, where: task.project_id == ^project.id, select: task),
        set: [updated_at: timestamp],
        inc: [version: 1]
      )

    TaskReporting.record(stream, tasks, actor_id, operation, timestamp)
  end

  defp confirm_open_tasks(project, attrs) do
    open =
      Repo.aggregate(
        from(t in Task, where: t.project_id == ^project.id and t.status != :done),
        :count
      )

    if open == 0 or attrs["confirm"] == true, do: :ok, else: {:error, {:open_tasks, open}}
  end

  def fetch_for_member(project_id, user_id), do: fetch_for_member(project_id, user_id, :visible)

  defp fetch_for_member(project_id, user_id, scope) do
    in_trash = scope == :trash

    with {:ok, project_id} <- Ecto.UUID.cast(project_id),
         {%Project{} = project, %Group{} = group, role} <-
           from(p in Project,
             join: g in Group,
             on: g.id == p.group_id,
             join: m in Member,
             on: m.group_id == g.id and m.user_id == ^user_id,
             where: p.id == ^project_id and is_nil(g.deleted_at),
             where: is_nil(p.deleted_at) != ^in_trash,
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
