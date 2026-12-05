defmodule SonimbusFiles.Integrations.DependencyHttp do
  @moduledoc false

  alias SonimbusFiles.Failure

  @timeout_ms 1_500

  def options(ca_file) do
    [
      connect_options: connection_options(ca_file),
      receive_timeout: @timeout_ms,
      headers: request_id_header(),
      compressed: false,
      redirect: false,
      retry: false
    ]
  end

  def json_body({:ok, %Req.Response{status: 200, body: body}}, _dependency, _operation),
    do: {:ok, body}

  def json_body({:ok, %Req.Response{status: status}}, dependency, operation),
    do: Failure.error(dependency, operation, :unexpected_status, status: status)

  def json_body({:error, exception}, dependency, operation),
    do: transport_failure(dependency, operation, exception)

  def transport_failure(dependency, operation, %Req.TransportError{reason: reason})
      when reason in [:timeout, :closed, :econnrefused, :nxdomain, :enetunreach, :ehostunreach] do
    Failure.error(dependency, operation, reason, exception_type: Req.TransportError)
  end

  def transport_failure(dependency, operation, %{__struct__: exception_type}) do
    Failure.error(dependency, operation, :request_failed, exception_type: exception_type)
  end

  def request_id_header do
    case Logger.metadata()[:request_id] do
      request_id when is_binary(request_id) -> [{"x-request-id", request_id}]
      _missing -> []
    end
  end

  defp connection_options(nil), do: [timeout: @timeout_ms]

  defp connection_options(ca_file),
    do: [timeout: @timeout_ms, transport_opts: [cacertfile: ca_file]]
end
