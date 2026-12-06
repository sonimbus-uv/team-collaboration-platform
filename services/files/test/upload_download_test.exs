defmodule SonimbusFiles.UploadDownloadTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test
  import Ecto.Query

  alias Broadway.Message
  alias SonimbusFiles.Auth.Revocations
  alias SonimbusFiles.Events.RevocationConsumer
  alias SonimbusFiles.Failure
  alias SonimbusFiles.Http.{AttachmentRouter, Router}
  alias SonimbusFiles.Integrations.Storage
  alias SonimbusFiles.Persistence.{Attachment, Repo, SessionRevocation}
  alias SonimbusFiles.Workers.PendingUploadCleanup

  @boundary "sonimbus-files-test-boundary"

  defmodule TokenVerifier do
    def verify("valid"), do: {:ok, Process.get(:test_identity)}
    def verify(_token), do: {:error, :unauthorized}
  end

  defmodule SessionChecker do
    def confirm(identity) do
      case Process.get(:test_session_result, :ok) do
        result when is_function(result, 1) -> result.(identity)
        result -> result
      end
    end
  end

  defmodule Permissions do
    @behaviour SonimbusFiles.ChannelPermissions

    @impl true
    def check(request) do
      send(self(), {:permission_check, request})

      case Process.get(:test_permission_result, {:ok, true}) do
        result when is_function(result, 1) -> result.(request)
        result -> result
      end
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
      for attachment <-
            Repo.all(from attachment in Attachment, where: attachment.channel_id == ^channel_id) do
        :ok = Storage.delete(attachment.object_key)
        Repo.delete!(attachment)
      end

      if revocation = Repo.get(SessionRevocation, identity.session_id) do
        Repo.delete!(revocation)
      end
    end)

    %{channel_id: channel_id, user_id: identity.user_id, session_id: identity.session_id}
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

  test "Core can associate only a ready attachment from its author and channel", context do
    %{channel_id: channel_id, user_id: user_id} = context
    token = "svc_" <> Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)

    override_config(AttachmentRouter, %{
      gateway_ip: {127, 0, 0, 1},
      token_digest: :crypto.hash(:sha256, token)
    })

    assert %{status: 201, resp_body: body} = upload(channel_id, "data.csv", "a,b")
    assert %{"data" => %{"file_id" => file_id}} = Jason.decode!(body)

    check = fn channel, author, credential ->
      query = URI.encode_query(channel_id: channel, author_id: author)

      conn(:get, "/internal/v1/files/#{file_id}/attachment?" <> query)
      |> put_req_header("authorization", "Bearer " <> credential)
      |> AttachmentRouter.call(AttachmentRouter.init([]))
    end

    assert %{status: 401} = check.(channel_id, user_id, "invalid")
    assert %{status: 200, resp_body: allowed} = check.(channel_id, user_id, token)
    assert %{"data" => %{"allowed" => true}} = Jason.decode!(allowed)

    assert %{status: 200, resp_body: wrong_channel} = check.(Ecto.UUID.generate(), user_id, token)
    assert %{"data" => %{"allowed" => false}} = Jason.decode!(wrong_channel)

    assert %{status: 200, resp_body: wrong_author} =
             check.(channel_id, Ecto.UUID.generate(), token)

    assert %{"data" => %{"allowed" => false}} = Jason.decode!(wrong_author)

    Repo.get!(Attachment, file_id) |> Ecto.Changeset.change(status: :pending) |> Repo.update!()
    assert %{status: 200, resp_body: pending} = check.(channel_id, user_id, token)
    assert %{"data" => %{"allowed" => false}} = Jason.decode!(pending)
  end

  test "pending cleanup deletes staged objects and preserves ready uploads", %{
    channel_id: channel_id
  } do
    assert %{status: 201} = upload(channel_id, "staged.csv", "x,y")
    assert %{status: 201} = upload(channel_id, "ready.csv", "a,b")

    staged = Repo.get_by!(Attachment, channel_id: channel_id, original_name: "staged.csv")
    cutoff = ~U[2001-01-01 00:00:00.000000Z]
    expired_at = DateTime.add(cutoff, -2, :day)

    staged
    |> Ecto.Changeset.change(status: :pending, inserted_at: expired_at)
    |> Repo.update!()

    PendingUploadCleanup.clean_expired(cutoff)

    assert Repo.get(Attachment, staged.id) == nil
    assert {:error, :not_found} = Storage.get(staged.object_key)

    assert %{status: :ready} =
             Repo.get_by(Attachment, channel_id: channel_id, original_name: "ready.csv")
  end

  test "discards a staged upload when Auth reports revocation at finalization", context do
    assert_upload_discards_staged_object(context, fn _identity -> {:error, :unauthorized} end)
  end

  test "a RabbitMQ revocation prevents finalization even if the Auth response was active",
       context do
    assert_upload_discards_staged_object(context, fn identity ->
      now = DateTime.utc_now()

      body =
        Jason.encode!(%{
          type: "session.revoked",
          version: 1,
          event_id: Ecto.UUID.generate(),
          occurred_at: DateTime.to_iso8601(now),
          payload: %{
            sid: identity.session_id,
            account_id: identity.user_id,
            client_type: "desktop",
            reason: "logout",
            revoked_at: DateTime.to_iso8601(now),
            session_expires_at: now |> DateTime.add(60, :second) |> DateTime.to_iso8601()
          }
        })

      message = %Message{data: body, acknowledger: {Broadway.NoopAcknowledger, nil, nil}}
      assert ^message = RevocationConsumer.handle_message(:default, message, nil)
      assert ^message = RevocationConsumer.handle_message(:default, message, nil)
      assert Repo.get!(SessionRevocation, identity.session_id).session_id == identity.session_id
      :ok
    end)
  end

  test "rejects malformed revocation messages without recording a session", %{
    session_id: session_id
  } do
    assert ExUnit.CaptureLog.capture_log(fn ->
             for {body, reason} <- [
                   {"{", :invalid_event_json},
                   {"{}", :invalid_event_envelope},
                   {String.duplicate("x", 8_193), :invalid_event_size}
                 ] do
               message = %Message{
                 data: body,
                 acknowledger: {Broadway.NoopAcknowledger, nil, nil}
               }

               assert %Message{status: {:failed, ^reason}} =
                        RevocationConsumer.handle_message(:default, message, nil)
             end
           end) =~ "Files operation failed"

    refute Repo.get(SessionRevocation, session_id)
  end

  test "leaves an upload pending when MinIO rejects the write", %{channel_id: channel_id} do
    config = Application.fetch_env!(:sonimbus_files, Storage)
    missing_bucket = "files-test-#{Ecto.UUID.generate()}"
    Application.put_env(:sonimbus_files, Storage, Keyword.put(config, :bucket, missing_bucket))

    try do
      assert upload(channel_id, "rejected.csv", "a,b\n1,2\n").status == 404
    after
      Application.put_env(:sonimbus_files, Storage, config)
    end

    attachment = Repo.get_by!(Attachment, channel_id: channel_id, original_name: "rejected.csv")
    assert attachment.status == :pending
    assert {:error, :not_found} = Storage.get(attachment.object_key)
  end

  test "refuses to serve missing or inconsistent objects", %{channel_id: channel_id} do
    assert %{status: 201, resp_body: body} = upload(channel_id, "broken.csv", "a,b\n1,2\n")
    assert %{"data" => %{"file_id" => file_id}} = Jason.decode!(body)
    attachment = Repo.get!(Attachment, file_id)
    path = "/api/v1/files/#{file_id}"

    assert :ok = Storage.put(attachment.object_key, "wrong size", "text/csv")

    assert ExUnit.CaptureLog.capture_log([metadata: [:attachment_id, :reason]], fn ->
             assert %{status: 503} = conn(:get, path) |> authorize() |> dispatch()
           end) =~ "reason=size_mismatch"

    assert :ok = Storage.delete(attachment.object_key)

    log =
      ExUnit.CaptureLog.capture_log([metadata: [:attachment_id, :reason]], fn ->
        assert %{status: 503} = conn(:get, path) |> authorize() |> dispatch()
      end)

    assert log =~ "reason=missing_object"
    assert log =~ "attachment_id=#{file_id}"
  end

  test "a download already authorized for the session finishes after revocation", context do
    %{channel_id: channel_id, session_id: session_id} = context
    contents = "a,b\n1,2\n"
    assert %{status: 201, resp_body: body} = upload(channel_id, "data.csv", contents)
    assert %{"data" => %{"file_id" => file_id}} = Jason.decode!(body)

    Process.put(:test_permission_result, fn %{action: :download_file} ->
      record_revocation(session_id)
      {:ok, true}
    end)

    path = "/api/v1/files/#{file_id}"
    assert %{status: 200, resp_body: ^contents} = conn(:get, path) |> authorize() |> dispatch()
    assert %{status: 401} = conn(:get, path) |> authorize() |> dispatch()
    assert upload(channel_id, "data.csv", contents).status == 401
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

  test "correlates dependency failures and keeps the diagnostic out of the HTTP response" do
    request_id = "files-dependency-failure-test"
    file_id = Ecto.UUID.generate()
    failure = Failure.error(:auth, :check_session, :unexpected_status, status: 500)
    Process.put(:test_session_result, failure)

    log =
      ExUnit.CaptureLog.capture_log(
        [metadata: [:request_id, :dependency, :operation, :reason, :status]],
        fn ->
          response =
            conn(:get, "/api/v1/files/#{file_id}")
            |> authorize()
            |> put_req_header("x-request-id", request_id)
            |> dispatch()

          assert response.status == 503
          assert get_resp_header(response, "x-request-id") == [request_id]

          assert Jason.decode!(response.resp_body) == %{
                   "status" => 503,
                   "type" => "/problems/service-unavailable",
                   "title" => "The operation is temporarily unavailable."
                 }
        end
      )

    assert log =~ "request_id=#{request_id}"
    assert log =~ "dependency=auth"
    assert log =~ "operation=check_session"
    assert log =~ "reason=unexpected_status"
    assert log =~ "status=500"
  end

  test "rejects a file above the configured limit", %{channel_id: channel_id} do
    config = Application.fetch_env!(:sonimbus_files, SonimbusFiles.Attachments.Upload)
    override_config(SonimbusFiles.Attachments.Upload, Keyword.put(config, :max_file_bytes, 8))

    assert upload(channel_id, "data.txt", "ninebytes").status == 413
  end

  defp assert_upload_discards_staged_object(%{channel_id: channel_id}, final_check) do
    attachments = from attachment in Attachment, where: attachment.channel_id == ^channel_id

    Process.put(:test_session_result, fn identity ->
      case Repo.one(attachments) do
        nil ->
          :ok

        %Attachment{status: :pending, object_key: object_key} ->
          assert {:ok, "a,b"} = Storage.get(object_key)
          send(self(), {:staged_upload, object_key})
          final_check.(identity)
      end
    end)

    assert upload(channel_id, "data.csv", "a,b").status == 401
    assert_received {:staged_upload, object_key}
    refute Repo.exists?(attachments)
    assert {:error, :not_found} = Storage.get(object_key)
  end

  defp record_revocation(session_id) do
    expiration = DateTime.add(DateTime.utc_now(), 60, :second)
    assert {:ok, :recorded} = Revocations.record(session_id, expiration)
  end

  defp upload(channel_id, filename, contents) do
    body =
      "--#{@boundary}\r\n" <>
        ~s(content-disposition: form-data; name="file"; filename="#{filename}"\r\n) <>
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
