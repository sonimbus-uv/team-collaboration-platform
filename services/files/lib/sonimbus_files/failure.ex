defmodule SonimbusFiles.Failure do
  @moduledoc """
  Diagnostic information carried to an HTTP or worker boundary.

  Contains only controlled reasons, exception types and stack frame locations.
  Payloads, credentials, SQL parameters and exception messages stay out of logs.
  """

  require Logger

  defstruct [:dependency, :operation, :reason, :exception_type, :origin, :status, :attachment_id]

  @type t :: %__MODULE__{
          dependency: atom(),
          operation: atom(),
          reason: atom(),
          exception_type: module() | nil,
          origin: String.t() | nil,
          status: non_neg_integer() | nil,
          attachment_id: Ecto.UUID.t() | nil
        }

  def error(dependency, operation, reason, attributes \\ []) do
    {:error,
     struct!(
       __MODULE__,
       [dependency: dependency, operation: operation, reason: reason] ++ attributes
     )}
  end

  def from_exception(dependency, operation, reason, exception, stacktrace) do
    error(dependency, operation, reason,
      exception_type: exception.__struct__,
      origin: origin(stacktrace)
    )
  end

  def log(%__MODULE__{} = failure, context \\ []) do
    metadata =
      failure
      |> Map.from_struct()
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)

    Logger.warning("Files operation failed", metadata ++ context)
  end

  defp origin([{module, function, arity_or_args, location} | _frames]) do
    arity = if is_list(arity_or_args), do: length(arity_or_args), else: arity_or_args
    "#{inspect(module)}.#{function}/#{arity}:#{location[:line]}"
  end

  defp origin(_stacktrace), do: nil
end
