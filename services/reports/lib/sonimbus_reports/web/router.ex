defmodule SonimbusReports.Router do
  use Phoenix.Router

  get "/health", SonimbusReports.ReportController, :health
  get "/api/v1/groups/:group_id/reports/messages", SonimbusReports.ReportController, :messages

  post "/api/v1/groups/:group_id/reports/messages/export/:file_format",
       SonimbusReports.ReportController,
       :export_messages

  get "/api/v1/groups/:group_id/reports/participation",
      SonimbusReports.ReportController,
      :participation

  get "/api/v1/groups/:group_id/reports/tasks", SonimbusReports.ReportController, :tasks

  post "/api/v1/groups/:group_id/reports/participation/export/:file_format",
       SonimbusReports.ReportController,
       :export_participation

  post "/api/v1/groups/:group_id/reports/tasks/export/:file_format",
       SonimbusReports.ReportController,
       :export_tasks
end
