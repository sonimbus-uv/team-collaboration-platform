defmodule SonimbusReports.Router do
  use Phoenix.Router

  get "/health", SonimbusReports.ReportController, :health
  get "/api/v1/groups/:group_id/reports/messages", SonimbusReports.ReportController, :messages
end
