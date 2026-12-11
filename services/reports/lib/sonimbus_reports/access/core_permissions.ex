defmodule SonimbusReports.Access.CorePermissions do
  @moduledoc "Checks group report permissions through the private HTTPS gateway."

  @behaviour SonimbusReports.Access.Permissions

  alias Sonimbus.{AccessTokens, HTTP}
  alias SonimbusReports.Access.ServiceCredential

  @path "/internal/v1/groups/check-access"
  @batch_size 40

  @impl true
  def check(account_id, group_id) do
    with {:ok, result} <- request(account_id, group_id, %{action: "view_reports"}) do
      decision(result)
    end
  end

  @impl true
  def member_names(account_id, group_id, ids) do
    ids
    |> Enum.chunk_every(@batch_size)
    |> Enum.reduce_while({:ok, %{}}, fn batch, {:ok, names} ->
      case lookup_names(account_id, group_id, batch) do
        {:ok, found} -> {:cont, {:ok, Map.merge(names, found)}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp lookup_names(account_id, group_id, ids) do
    with {:ok, result} <-
           request(account_id, group_id, %{action: "report_member_names", member_ids: ids}),
         :ok <- decision(result),
         %{"member_names" => names} when is_map(names) <- result do
      {:ok, names}
    else
      {:error, _reason} = error -> error
      _ -> {:error, :unavailable}
    end
  end

  defp request(account_id, group_id, params) do
    config = Application.fetch_env!(:sonimbus_reports, __MODULE__)
    params = Map.merge(params, %{user_id: account_id, group_id: group_id})

    with {:ok, headers} <- ServiceCredential.headers(config[:credential_path]),
         {:ok, 200, body} <-
           HTTP.request(:post, config[:url] <> @path, headers,
             json: params,
             cacertfile: config[:cacertfile]
           ),
         {:ok, result} <- AccessTokens.decode_json_object(body) do
      {:ok, result}
    else
      _ -> {:error, :unavailable}
    end
  end

  defp decision(%{"allowed" => true}), do: :ok
  defp decision(%{"allowed" => false}), do: {:error, :forbidden}
  defp decision(_result), do: {:error, :unavailable}
end
