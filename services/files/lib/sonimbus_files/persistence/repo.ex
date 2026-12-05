defmodule SonimbusFiles.Persistence.Repo do
  use Ecto.Repo, otp_app: :sonimbus_files, adapter: Ecto.Adapters.Postgres

  alias SonimbusFiles.Failure

  def with_failure_context(operation, query) do
    query.()
  rescue
    exception in [DBConnection.ConnectionError, Postgrex.Error, Ecto.StaleEntryError] ->
      Failure.from_exception(
        :postgres,
        operation,
        database_reason(exception),
        exception,
        __STACKTRACE__
      )
  end

  defp database_reason(%Postgrex.Error{postgres: %{code: code}}) when is_atom(code), do: code
  defp database_reason(%Ecto.StaleEntryError{}), do: :stale_attachment
  defp database_reason(_exception), do: :database_error
end
