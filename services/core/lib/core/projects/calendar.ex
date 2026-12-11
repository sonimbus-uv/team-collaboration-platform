defmodule Core.Projects.Calendar do
  import Ecto.Changeset, only: [validate_change: 3]

  alias Core.Repo

  def today(time_zone \\ Application.fetch_env!(:core, :projects_time_zone)) do
    with {:ok, %{rows: [[date]]}} <-
           Repo.query("SELECT (CURRENT_TIMESTAMP AT TIME ZONE $1)::date", [time_zone]) do
      {:ok, date}
    end
  end

  def today! do
    case today() do
      {:ok, date} -> date
      {:error, exception} -> raise exception
    end
  end

  def validate_date(changeset, field) do
    validate_change(changeset, field, fn
      ^field, %Date{} = date ->
        if Date.before?(date, today!()), do: [{field, "must be today or later"}], else: []

      ^field, nil ->
        []
    end)
  end
end
