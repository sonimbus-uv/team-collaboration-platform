defmodule Core.Messaging.AttachmentAuthority do
  @timeout_ms 1_500
  @max_response_bytes 4_096

  def confirm(nil, _channel_id, _author_id), do: {:ok, nil}

  def confirm(file_id, channel_id, author_id) do
    authority = Application.get_env(:core, :attachment_authority, __MODULE__)
    authority.check(file_id, channel_id, author_id)
  end

  def check(file_id, channel_id, author_id) do
    case Application.get_env(:core, __MODULE__) do
      nil -> {:error, :unavailable}
      config -> request(config, file_id, channel_id, author_id)
    end
  end

  defp request(config, file_id, channel_id, author_id) do
    query = URI.encode_query(channel_id: channel_id, author_id: author_id)
    url = %{config.origin | path: "/internal/v1/files/#{file_id}/attachment", query: query}
    headers = [{~c"authorization", String.to_charlist("Bearer " <> config.credential)}]

    ssl_options = [
      verify: :verify_peer,
      cacertfile: String.to_charlist(config.ca_file),
      customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
    ]

    options = [
      timeout: @timeout_ms,
      connect_timeout: 500,
      autoredirect: false,
      ssl: ssl_options
    ]

    with {:ok, {{_, 200, _}, _, body}} when byte_size(body) <= @max_response_bytes <-
           :httpc.request(
             :get,
             {url |> URI.to_string() |> String.to_charlist(), headers},
             options,
             body_format: :binary
           ),
         {:ok, %{"data" => data}} <- Jason.decode(body) do
      attachment_data(data)
    else
      _failure -> {:error, :unavailable}
    end
  end

  defp attachment_data(%{
         "allowed" => true,
         "filename" => filename,
         "media_type" => media_type,
         "size_bytes" => size_bytes
       })
       when is_binary(filename) and is_binary(media_type) and is_integer(size_bytes) and
              size_bytes > 0 do
    {:ok, %{filename: filename, media_type: media_type, size_bytes: size_bytes}}
  end

  defp attachment_data(%{"allowed" => false}), do: {:error, :invalid_attachment}
  defp attachment_data(_invalid), do: {:error, :unavailable}
end
