defmodule SonimbusFiles.Auth.Identity do
  @moduledoc "Authenticates an access token and checks whether its session is active."

  alias SonimbusFiles.Auth.{AccessToken, Revocations, SessionCheck}

  def authenticate(token) do
    token_verifier = Application.get_env(:sonimbus_files, :access_token_verifier, AccessToken)

    with {:ok, identity} <- token_verifier.verify(token),
         :ok <- Revocations.ensure_active(identity.session_id),
         :ok <- confirm(identity) do
      {:ok, identity}
    end
  end

  def confirm(identity) do
    session_checker = Application.get_env(:sonimbus_files, :session_checker, SessionCheck)
    session_checker.confirm(identity)
  end
end
