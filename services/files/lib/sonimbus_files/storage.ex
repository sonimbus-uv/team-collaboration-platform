defmodule SonimbusFiles.Storage do
  @spec put(String.t(), binary(), String.t()) :: :ok | {:error, term()}
  def put(key, contents, media_type) when is_binary(contents) do
    case request(:put, key, body: contents, headers: [{"content-type", media_type}]) do
      {:ok, _response} -> :ok
      {:error, _reason} = failure -> failure
    end
  end

  @spec get(String.t()) :: {:ok, binary()} | {:error, term()}
  def get(key) do
    case request(:get, key, []) do
      {:ok, %Req.Response{body: contents}} -> {:ok, contents}
      {:error, _reason} = failure -> failure
    end
  end

  @spec delete(String.t()) :: :ok | {:error, term()}
  def delete(key) do
    case request(:delete, key, []) do
      {:ok, _response} -> :ok
      {:error, _reason} = failure -> failure
    end
  end

  defp request(method, key, options) do
    config = Application.fetch_env!(:sonimbus_files, __MODULE__)
    access_key = System.get_env("MINIO_ROOT_USER")
    secret = System.get_env("MINIO_ROOT_PASSWORD")

    if access_key in [nil, ""] or secret in [nil, ""] do
      {:error, :missing_storage_credentials}
    else
      endpoint = config |> Keyword.fetch!(:endpoint) |> String.trim_trailing("/")
      segments = [Keyword.fetch!(config, :bucket) | String.split(key, "/")]

      path =
        Enum.map_join(segments, "/", &URI.encode(&1, fn byte -> URI.char_unreserved?(byte) end))

      request_options = [
        method: method,
        url: endpoint <> "/" <> path,
        aws_sigv4: [
          access_key_id: access_key,
          secret_access_key: secret,
          service: :s3,
          region: Keyword.fetch!(config, :region)
        ],
        raw: true,
        redirect: false,
        retry: false
      ]

      case Req.request(request_options ++ options) do
        {:ok, %Req.Response{status: status} = response} when status in 200..299 ->
          {:ok, response}

        {:ok, %Req.Response{status: 404}} ->
          {:error, :not_found}

        {:ok, %Req.Response{status: status}} ->
          {:error, {:storage_http_status, status}}

        {:error, %{__struct__: type}} ->
          {:error, {:storage_request_failed, type}}
      end
    end
  end
end
