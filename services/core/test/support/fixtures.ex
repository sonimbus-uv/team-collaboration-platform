defmodule Core.Fixtures do
  @moduledoc "Datos de prueba del contexto Community."

  alias Core.Community

  def user_id, do: Ecto.UUID.generate()

  def group_fixture(owner_id, attrs \\ %{}) do
    {:ok, group} = Community.create_group(owner_id, Enum.into(attrs, %{"name" => "Equipo expo"}))
    group
  end

  def invitation_fixture(group, creator_id, attrs \\ %{}) do
    {:ok, invitation} = Community.create_invitation(group.id, creator_id, attrs)
    invitation
  end

  def channel_fixture(group, admin_id, attrs \\ %{}) do
    attrs = Enum.into(attrs, %{"name" => "general", "type" => "text"})
    {:ok, channel} = Community.create_channel(group.id, admin_id, attrs)
    channel
  end

  def member_fixture(group, user_id, role) do
    Core.Repo.insert!(%Community.Member{group_id: group.id, user_id: user_id, role: role})
  end

  def project_fixture(group, admin_id, attrs \\ %{}) do
    attrs = Enum.into(attrs, %{"name" => "Sitio web"})
    {:ok, project} = Core.Projects.create_project(group.id, admin_id, attrs)
    project
  end

  def task_fixture(project, user_id, attrs \\ %{}) do
    attrs = Enum.into(attrs, %{"title" => "Diseñar portada"})
    {:ok, task} = Core.Tasks.create_task(project.id, user_id, attrs)
    task
  end

  def notification_fixture(recipient_id, attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{type: :"role.changed", group_id: nil, payload: %{}, created_at: nil})

    {:ok, [notification]} =
      Core.Notifications.notify([recipient_id], attrs.type, attrs.group_id, attrs.payload)

    if attrs.created_at do
      import Ecto.Query

      Core.Repo.update_all(
        from(n in Core.Notifications.Notification, where: n.id == ^notification.id),
        set: [created_at: attrs.created_at]
      )

      Core.Repo.reload!(notification)
    else
      notification
    end
  end
end
