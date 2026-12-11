defmodule SonimbusReports.TestSession do
  @moduledoc false

  @behaviour SonimbusReports.Access.Session

  @account_id "11111111-1111-4111-8111-111111111111"
  @sid "22222222-2222-4222-8222-222222222222"

  @impl true
  def check("active") do
    {:ok,
     %{
       account_id: @account_id,
       sid: @sid,
       active: true,
       session_expires_at: DateTime.utc_now() |> DateTime.add(600) |> DateTime.to_iso8601()
     }}
  end

  def check("inactive"),
    do: {:ok, %{account_id: @account_id, sid: @sid, active: false, session_expires_at: nil}}

  def check("auth-down"), do: {:error, :unavailable}
end

defmodule SonimbusReports.TestPermissions do
  @moduledoc false

  @behaviour SonimbusReports.Access.Permissions

  @impl true
  def check("11111111-1111-4111-8111-111111111111", group_id) do
    case group_id do
      "33333333-3333-4333-8333-333333333333" -> :ok
      "44444444-4444-4444-8444-444444444444" -> {:error, :forbidden}
      "55555555-5555-4555-8555-555555555555" -> {:error, :unavailable}
    end
  end

  @impl true
  def member_names(account_id, group_id, ids) do
    with :ok <- check(account_id, group_id) do
      {:ok, Map.new(ids, &{&1, "Ana López"})}
    end
  end
end
