defmodule SonimbusReports.Endpoint do
  use Phoenix.Endpoint, otp_app: :sonimbus_reports

  plug SonimbusReports.Router
end
