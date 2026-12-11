defmodule CoreWeb.Router do
  use CoreWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", CoreWeb do
    pipe_through :api

    get "/health", HealthController, :show
  end

  pipeline :authenticated do
    plug CoreWeb.Plugs.Authenticate
  end

  scope "/api/v1", CoreWeb do
    pipe_through [:api, :authenticated]

    resources "/groups", GroupController, only: [:index, :create, :show, :update, :delete] do
      resources "/channels", ChannelController, only: [:index, :create, :update, :delete]
      resources "/members", MemberController, only: [:index]
      resources "/invitations", InvitationController, only: [:index, :create, :delete]
      resources "/projects", ProjectController, only: [:index, :create]
    end

    post "/groups/:id/archive", GroupController, :archive
    get "/groups/:group_id/files", SharedAttachmentController, :index
    delete "/groups/:group_id/members/me", MemberController, :leave
    patch "/groups/:group_id/members/:user_id", MemberController, :update
    post "/groups/:group_id/members/:user_id/expel", ModerationController, :expel
    post "/groups/:group_id/members/:user_id/ban", ModerationController, :ban
    get "/groups/:group_id/bans", ModerationController, :index
    delete "/groups/:group_id/bans/:user_id", ModerationController, :delete
    get "/groups/:group_id/roles", RoleController, :index
    put "/groups/:group_id/roles/:role/permissions", RoleController, :update

    get "/projects/:id", ProjectController, :show
    patch "/projects/:id", ProjectController, :update
    delete "/projects/:id", ProjectController, :delete
    post "/projects/:id/finalize", ProjectController, :finalize
    post "/projects/:id/restore", ProjectController, :restore
    post "/projects/:id/archive", ProjectController, :archive
    get "/projects/:project_id/tasks", TaskController, :index
    post "/projects/:project_id/tasks", TaskController, :create
    get "/tasks/:id", TaskController, :show
    patch "/tasks/:id", TaskController, :update
    delete "/tasks/:id", TaskController, :delete
    put "/tasks/:id/assignee", TaskController, :assign
    put "/tasks/:id/status", TaskController, :status

    get "/channels/:channel_id/messages", MessageController, :index
    patch "/channels/:channel_id/messages/:id", MessageController, :update
    delete "/channels/:channel_id/messages/:id", MessageController, :delete
    post "/channels/:channel_id/messages/:id/reactions", MessageController, :react
    post "/channels/:channel_id/voice-token", VoiceController, :create

    get "/me/notifications", NotificationController, :index
    post "/me/notifications/read-all", NotificationController, :read_all
    post "/me/notifications/:id/read", NotificationController, :read

    get "/me/profile", ProfileController, :show
    put "/me/profile", ProfileController, :update

    # El código va en el cuerpo y no en la ruta, para que no quede en los
    # registros de acceso.
    post "/invitations/join", InvitationController, :join
  end
end
