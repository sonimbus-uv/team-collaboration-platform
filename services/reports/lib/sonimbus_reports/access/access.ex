defmodule SonimbusReports.Access.Session do
  @moduledoc """
  Validates the user JWT, then checks the validated sub and sid with Auth.
  Returns the individual Auth response after checking that both IDs match the
  validated claims and that an active response has a valid future expiry.
  """

  @callback check(String.t()) ::
              {:ok,
               %{
                 account_id: String.t(),
                 sid: String.t(),
                 active: boolean(),
                 session_expires_at: String.t() | nil
               }}
              | {:error, :invalid_session | :unavailable}
end

defmodule SonimbusReports.Access.Permissions do
  @moduledoc "Checks in Core whether an account may read the given group's report."

  @callback check(String.t(), String.t()) :: :ok | {:error, :forbidden | :unavailable}
  @callback member_names(String.t(), String.t(), [String.t()]) ::
              {:ok, map()} | {:error, :forbidden | :unavailable}
end

defmodule SonimbusReports.Access do
  @moduledoc "Authorizes Reports requests against Auth and Core."

  require Logger

  def authorize(token, group_id) do
    with {:ok, account_id} <- check_session(token),
         :ok <- check_permissions(account_id, group_id) do
      {:ok, account_id}
    end
  end

  def member_names(_account_id, _group_id, []), do: {:ok, %{}}

  def member_names(account_id, group_id, ids) do
    with {:ok, permissions} <- dependency(:permissions_checker),
         {:ok, names} <- permissions.member_names(account_id, group_id, ids) do
      {:ok, names}
    else
      {:error, :forbidden} = error ->
        error

      _ ->
        unavailable(:member_names)
        {:ok, %{}}
    end
  end

  defp check_session(token) do
    with {:ok, session} <- dependency(:session_checker),
         {:ok, account_id} <- active_account(session.check(token)) do
      {:ok, account_id}
    else
      {:error, :invalid_session} = error -> error
      {:error, :unavailable} -> unavailable(:check_session)
    end
  end

  defp check_permissions(account_id, group_id) do
    with {:ok, permissions} <- dependency(:permissions_checker),
         :ok <- permissions.check(account_id, group_id) do
      :ok
    else
      {:error, :forbidden} = error -> error
      _ -> unavailable(:check_permissions)
    end
  end

  defp active_account(
         {:ok, %{active: true, account_id: account_id, sid: sid, session_expires_at: expiry}}
       )
       when is_binary(account_id) and is_binary(sid) and is_binary(expiry),
       do: {:ok, account_id}

  defp active_account({:ok, %{active: false, session_expires_at: nil}}),
    do: {:error, :invalid_session}

  defp active_account({:error, :invalid_session}), do: {:error, :invalid_session}
  defp active_account(_response), do: {:error, :unavailable}

  defp unavailable(operation) do
    Logger.warning("Reports authorization dependency unavailable", operation: operation)
    {:error, :unavailable}
  end

  defp dependency(key) do
    case Application.fetch_env(:sonimbus_reports, key) do
      {:ok, module} when is_atom(module) and not is_nil(module) -> {:ok, module}
      _ -> {:error, :unavailable}
    end
  end
end
