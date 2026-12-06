defmodule SonimbusReports.Endpoint do
  use Phoenix.Endpoint, otp_app: :sonimbus_reports

  plug Plug.RequestId
  plug SonimbusReports.Router
end
