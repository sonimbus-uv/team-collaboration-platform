defmodule Core.AttachmentAuthorityHelpers do
  import ExUnit.Callbacks, only: [on_exit: 1]

  def allow_attachment(file_id, channel_id, author_id) do
    override_config(:test_attachment, {file_id, channel_id, author_id})
    override_config(:attachment_authority, __MODULE__)
  end

  def check(file_id, channel_id, author_id) do
    if Application.get_env(:core, :test_attachment) == {file_id, channel_id, author_id} do
      {:ok, %{filename: "test.csv", media_type: "text/csv", size_bytes: 3}}
    else
      {:error, :invalid_attachment}
    end
  end

  defp override_config(key, value) do
    previous = Application.fetch_env(:core, key)
    Application.put_env(:core, key, value)

    on_exit(fn ->
      case previous do
        {:ok, original} -> Application.put_env(:core, key, original)
        :error -> Application.delete_env(:core, key)
      end
    end)
  end
end
