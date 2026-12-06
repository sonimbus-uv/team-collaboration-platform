defmodule SonimbusFiles.Integrations.ServiceCredential do
  @moduledoc false

  alias SonimbusFiles.Failure

  def read(path, dependency) when is_binary(path) do
    case File.read(path) do
      {:ok, contents} -> validate(String.trim(contents), dependency)
      {:error, reason} -> Failure.error(dependency, :read_service_credential, reason)
    end
  end

  def read(_missing, dependency),
    do: Failure.error(dependency, :read_service_credential, :missing_configuration)

  defp validate("svc_" <> encoded = token, dependency) do
    case Base.url_decode64(encoded, padding: false) do
      {:ok, <<_::256>>} -> {:ok, token}
      _invalid -> invalid_credential(dependency)
    end
  end

  defp validate(_invalid, dependency), do: invalid_credential(dependency)

  defp invalid_credential(dependency),
    do: Failure.error(dependency, :read_service_credential, :invalid_credential)
end
