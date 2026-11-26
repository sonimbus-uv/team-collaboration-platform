defmodule SonimbusFiles.UploadDownloadTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias SonimbusFiles.{Attachment, Repo, Storage}
  alias SonimbusFiles.Http.Router

  @boundary "sonimbus-files-test-boundary"

  defmodule TokenVerifier do
    def verify("valid"), do: {:ok, Process.get(:test_identity)}
    def verify(_token), do: {:error, :unauthorized}
  end

  defmodule SessionChecker do
    def confirm(_identity), do: Process.get(:test_session_result, :ok)
  end

  defmodule Permissions do
    @behaviour SonimbusFiles.ChannelPermissions

    @impl true
    def check(request) do
      send(self(), {:permission_check, request})
      Process.get(:test_permission_result, {:ok, true})
    end
  end

  setup do
    identity = %{user_id: Ecto.UUID.generate(), session_id: Ecto.UUID.generate()}
    channel_id = Ecto.UUID.generate()
    Process.put(:test_identity, identity)

    override_config(:access_token_verifier, TokenVerifier)
    override_config(:session_checker, SessionChecker)
    override_config(:channel_permissions, Permissions)

    on_exit(fn ->
      import Ecto.Query

      for attachment <-
            Repo.all(from attachment in Attachment, where: attachment.channel_id == ^channel_id) do
        :ok = Storage.delete(attachment.object_key)
        Repo.delete!(attachment)
      end
    end)

    %{channel_id: channel_id, user_id: identity.user_id}
  end

  test "stores an authorized upload and downloads it using the stored channel", context do
    %{channel_id: channel_id, user_id: user_id} = context
    contents = "a,b\n1,2\n"
    response = upload(channel_id, "data.csv", contents)

    assert response.status == 201
    assert %{"data" => %{"file_id" => file_id}} = Jason.decode!(response.resp_body)

    assert_receive {:permission_check,
                    %{user_id: ^user_id, channel_id: ^channel_id, action: :upload_file}}

    assert %Attachment{status: :ready, uploader_id: ^user_id, media_type: "text/csv"} =
             Repo.get!(Attachment, file_id)

    response = conn(:get, "/api/v1/files/#{file_id}") |> authorize() |> dispatch()

    assert response.status == 200
    assert response.resp_body == contents

    assert get_resp_header(response, "content-disposition") == [
             "attachment; filename*=UTF-8''data.csv"
           ]

    assert_receive {:permission_check,
                    %{user_id: ^user_id, channel_id: ^channel_id, action: :download_file}}

    Process.put(:test_permission_result, {:ok, false})
    assert (conn(:get, "/api/v1/files/#{file_id}") |> authorize() |> dispatch()).status == 403
  end

  test "does not consult Core for an inactive session", %{channel_id: channel_id} do
    Process.put(:test_session_result, {:error, :unauthorized})

    assert upload(channel_id, "data.csv", "a,b").status == 401
    refute_receive {:permission_check, _request}
  end

  test "fails closed when Core denies access or cannot return a decision", %{
    channel_id: channel_id
  } do
    Process.put(:test_permission_result, {:ok, false})
    assert upload(channel_id, "data.csv", "a,b").status == 403

    Process.put(:test_permission_result, {:error, :unavailable})
    assert upload(channel_id, "data.csv", "a,b").status == 503

    Process.put(:test_permission_result, {:ok, "true"})
    assert upload(channel_id, "data.csv", "a,b").status == 503
  end

  test "rejects a file that does not match its extension", %{channel_id: channel_id} do
    assert upload(channel_id, "fake.png", "this is not a PNG file").status == 415
  end

  test "rejects a file above the configured limit", %{channel_id: channel_id} do
    config = Application.fetch_env!(:sonimbus_files, SonimbusFiles.Upload)
    override_config(SonimbusFiles.Upload, Keyword.put(config, :max_file_bytes, 8))

    assert upload(channel_id, "data.txt", "ninebytes").status == 413
  end

  defp upload(channel_id, filename, contents) do
    body =
      "--#{@boundary}\r\n" <>
        "content-disposition: form-data; name=\"file\"; filename=\"#{filename}\"\r\n" <>
        "content-type: application/octet-stream\r\n\r\n" <>
        contents <> "\r\n--#{@boundary}--\r\n"

    conn(:post, "/api/v1/channels/#{channel_id}/files", body)
    |> put_req_header("content-type", "multipart/form-data; boundary=#{@boundary}")
    |> authorize()
    |> dispatch()
  end

  defp authorize(conn), do: put_req_header(conn, "authorization", "Bearer valid")
  defp dispatch(conn), do: Router.call(conn, Router.init([]))

  defp override_config(key, value) do
    previous = Application.fetch_env(:sonimbus_files, key)
    Application.put_env(:sonimbus_files, key, value)

    on_exit(fn ->
      case previous do
        {:ok, original} -> Application.put_env(:sonimbus_files, key, original)
        :error -> Application.delete_env(:sonimbus_files, key)
      end
    end)
  end
end
