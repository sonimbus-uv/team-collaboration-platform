defmodule SonimbusReports.StorageError do
  @moduledoc false

  require Logger

  def unavailable(operation, error, stacktrace) do
    Logger.error("Reports database operation failed\n" <> safe_stacktrace(stacktrace),
      operation: operation,
      error_type: error.__struct__
    )

    {:error, :storage_unavailable}
  end

  defp safe_stacktrace(stacktrace) do
    stacktrace
    |> Enum.map(fn
      {module, function, args, location} when is_list(args) ->
        {module, function, length(args), location}

      frame ->
        frame
    end)
    |> Exception.format_stacktrace()
  end
end
