defmodule SonimbusFiles.Auth.Identity do
  alias SonimbusFiles.Auth.{AccessToken, SessionCheck}

  def authenticate(token) do
    token_verifier = Application.get_env(:sonimbus_files, :access_token_verifier, AccessToken)
    session_checker = Application.get_env(:sonimbus_files, :session_checker, SessionCheck)

    with {:ok, identity} <- token_verifier.verify(token),
         :ok <- session_checker.confirm(identity) do
      {:ok, identity.user_id}
    end
  end
end
