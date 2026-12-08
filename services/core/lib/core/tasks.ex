defmodule Core.Tasks do
  import Ecto.Query

  alias Core.Authorization
  alias Core.Community.{Group, Member}
  alias Core.Projects
  alias Core.Projects.{Project, Task}
  alias Core.{Notifications, Outbox, Realtime, Repo}

  def list_tasks(project_id, user_id) do
    with {:ok, project, _group, _role} <- Projects.fetch_for_member(project_id, user_id) do
      {:ok,
       Repo.all(
         from t in Task,
           where: t.project_id == ^project.id,
           order_by: [asc: t.inserted_at, asc: t.id]
       )}
    end
  end

  def create_task(project_id, user_id, attrs) do
    with {:ok, project, group, _role} <- Projects.fetch_for_member(project_id, user_id),
         :ok <- require_writable(project, group),
         {:ok, task} <-
           %Task{project_id: project.id}
           |> Task.create_changeset(
             Map.take(attrs, ["title", "description", "due_date"]),
             user_id
           )
           |> Repo.insert() do
      task = Repo.reload!(task)
      broadcast(group, "task.created", task)
      {:ok, task}
    end
  end

  def get_task(task_id, user_id) do
    with {:ok, task, _project, _group, _role} <- fetch_for_member(task_id, user_id) do
      {:ok, task}
    end
  end

  def update_task(task_id, user_id, attrs) do
    with {:ok, task, project, group, _role} <- fetch_for_member(task_id, user_id),
         :ok <- require_writable(project, group),
         {:ok, version} <- cast_version(attrs),
         changeset =
           Task.update_changeset(task, Map.take(attrs, ["title", "description", "due_date"])),
         :ok <- validate(changeset) do
      apply_versioned(task, group, version, changeset.changes)
    end
  end

  def assign_task(task_id, user_id, attrs) do
    with {:ok, task, project, group, role} <- fetch_for_member(task_id, user_id),
         :ok <- require_writable(project, group),
         :ok <- Authorization.authorize(group.id, role, :manage_projects),
         {:ok, version} <- cast_version(attrs),
         {:ok, assignee_id} <- cast_assignee(group.id, attrs) do
      changes = if task.assignee_id == assignee_id, do: %{}, else: %{assignee_id: assignee_id}
      apply_versioned(task, group, version, changes)
    end
  end

  def change_status(task_id, user_id, attrs) do
    with {:ok, task, project, group, role} <- fetch_for_member(task_id, user_id),
         :ok <- require_writable(project, group),
         :ok <- require_assignee_or_admin(task, user_id, role),
         {:ok, version} <- cast_version(attrs),
         {:ok, status} <- cast_status(attrs) do
      changes =
        if task.status == status,
          do: %{},
          else: %{status: status, status_changed_at: DateTime.utc_now()}

      apply_versioned(task, group, version, changes)
    end
  end

  defp cast_assignee(_group_id, %{"assignee_id" => nil}), do: {:ok, nil}

  defp cast_assignee(group_id, %{"assignee_id" => id}) when is_binary(id) do
    with {:ok, id} <- cast_uuid(id),
         true <-
           Repo.exists?(from m in Member, where: m.group_id == ^group_id and m.user_id == ^id) do
      {:ok, id}
    else
      _ -> {:error, field_error(:assignee_id, "must be a member of the group")}
    end
  end

  defp cast_assignee(_group_id, _attrs),
    do: {:error, field_error(:assignee_id, "is required (use null to remove it)")}

  defp cast_uuid(id) do
    case Ecto.UUID.cast(id) do
      {:ok, id} -> {:ok, id}
      :error -> :error
    end
  end

  defp cast_status(%{"status" => status}) when is_binary(status) do
    case Enum.find(Task.statuses(), &(Atom.to_string(&1) == status)) do
      nil -> {:error, field_error(:status, "is invalid")}
      status -> {:ok, status}
    end
  end

  defp cast_status(_attrs), do: {:error, field_error(:status, "is invalid")}

  defp require_assignee_or_admin(%Task{assignee_id: user_id}, user_id, _role), do: :ok
  defp require_assignee_or_admin(_task, _user_id, :admin), do: :ok
  defp require_assignee_or_admin(_task, _user_id, _role), do: {:error, :forbidden}

  def delete_task(task_id, user_id) do
    with {:ok, task, project, group, role} <- fetch_for_member(task_id, user_id),
         :ok <- require_writable(project, group),
         :ok <- require_creator_or_admin(task, user_id, role),
         {_count, _} <- Repo.delete_all(from t in Task, where: t.id == ^task.id) do
      Realtime.broadcast_to_members(group.id, "task.deleted", %{
        id: task.id,
        project_id: task.project_id,
        group_id: group.id
      })

      :ok
    end
  end

  def update_versioned(task, version, changes) do
    now = DateTime.utc_now()

    case Repo.update_all(
           from(t in Task, where: t.id == ^task.id and t.version == ^version, select: t),
           set: Keyword.new(changes) ++ [updated_at: now],
           inc: [version: 1]
         ) do
      {1, [updated]} ->
        {:ok, updated}

      {0, _} ->
        case Repo.get(Task, task.id) do
          nil -> {:error, :not_found}
          current -> {:error, {:version_conflict, current}}
        end
    end
  end

  def apply_versioned(task, group, version, changes) when map_size(changes) == 0 do
    if task.version == version, do: {:ok, task}, else: conflict(task, group, version)
  end

  def apply_versioned(task, group, version, changes) do
    Repo.transact(fn ->
      with {:ok, updated} <- update_versioned(task, version, changes),
           {:ok, _event} <- Outbox.enqueue("task.updated", event_payload(group, updated)) do
        notifications =
          case changes do
            %{assignee_id: id} when is_binary(id) ->
              Notifications.insert_notifications([id], :"task.assigned", group.id, %{
                project_id: updated.project_id,
                task_id: updated.id
              })

            _ ->
              []
          end

        {:ok, {updated, notifications}}
      end
    end)
    |> case do
      {:ok, {updated, notifications}} ->
        Notifications.broadcast_notifications(notifications)
        broadcast(group, "task.updated", updated)
        {:ok, updated}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def fetch_for_member(task_id, user_id) do
    with {:ok, task_id} <- Ecto.UUID.cast(task_id),
         {%Task{} = task, %Project{} = project, %Group{} = group, role} <-
           from(t in Task,
             join: p in Project,
             on: p.id == t.project_id,
             join: g in Group,
             on: g.id == p.group_id,
             join: m in Member,
             on: m.group_id == g.id and m.user_id == ^user_id,
             where: t.id == ^task_id and is_nil(g.deleted_at),
             select: {t, p, g, m.role}
           )
           |> Repo.one() do
      {:ok, task, project, group, role}
    else
      _ -> {:error, :not_found}
    end
  end

  def require_writable(%Project{archived_at: project_archived}, %Group{
        archived_at: group_archived
      }) do
    cond do
      group_archived -> {:error, :group_archived}
      project_archived -> {:error, :project_archived}
      true -> :ok
    end
  end

  def cast_version(%{"version" => version}) when is_integer(version) and version >= 1,
    do: {:ok, version}

  def cast_version(_attrs), do: {:error, field_error(:version, "must be a positive integer")}

  def field_error(field, message) do
    Ecto.Changeset.add_error(Ecto.Changeset.change({%{}, %{field => :string}}), field, message)
  end

  def broadcast(group, event, %Task{} = task) do
    Realtime.broadcast_to_members(group.id, event, event_payload(group, task))
  end

  def event_payload(group, %Task{} = task) do
    %{
      id: task.id,
      project_id: task.project_id,
      group_id: group.id,
      title: task.title,
      description: task.description,
      due_date: task.due_date,
      status: task.status,
      assignee_id: task.assignee_id,
      created_by: task.created_by,
      version: task.version,
      status_changed_at: task.status_changed_at
    }
  end

  defp conflict(task, _group, _version) do
    case Repo.get(Task, task.id) do
      nil -> {:error, :not_found}
      current -> {:error, {:version_conflict, current}}
    end
  end

  defp validate(%Ecto.Changeset{valid?: true}), do: :ok
  defp validate(%Ecto.Changeset{} = changeset), do: {:error, changeset}

  defp require_creator_or_admin(%Task{created_by: user_id}, user_id, _role), do: :ok
  defp require_creator_or_admin(_task, _user_id, :admin), do: :ok
  defp require_creator_or_admin(_task, _user_id, _role), do: {:error, :forbidden}
end
