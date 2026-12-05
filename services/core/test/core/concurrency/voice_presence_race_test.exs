defmodule Core.Concurrency.VoicePresenceRaceTest do
  use ExUnit.Case, async: false

  import Core.Fixtures
  import Core.ConcurrencyCase, only: [race: 1]

  import Core.AccessTokenHelpers
  import Phoenix.ChannelTest, only: [subscribe_and_join: 3, leave: 1]

  alias CoreWeb.{Presence, UserSocket}

  @moduletag :concurrency
  @endpoint CoreWeb.Endpoint

  setup do
    Core.DataCase.setup_sandbox(%{async: false})
    owner = user_id()
    group = group_fixture(owner)
    voice = channel_fixture(group, owner, %{"name" => "sala", "type" => "voice"})
    %{owner: owner, group: group, voice: voice}
  end

  defp socket_for(user) do
    {:ok, socket} =
      Phoenix.ChannelTest.connect(UserSocket, %{}, connect_info: %{auth_token: token_for(user)})

    socket
  end

  defp join(ctx, socket) do
    {:ok, _reply, joined} = subscribe_and_join(socket, "voice:#{ctx.voice.id}", %{})
    joined
  end

  defp present(ctx), do: "voice:#{ctx.voice.id}" |> Presence.list() |> Map.keys() |> Enum.sort()

  defp eventually(fun, attempts \\ 80) do
    cond do
      fun.() -> :ok
      attempts == 0 -> flunk("la presencia no convergió")
      true -> Process.sleep(50) && eventually(fun, attempts - 1)
    end
  end

  defp members(ctx, count) do
    for _ <- 1..count do
      user = user_id()
      member_fixture(ctx.group, user, :member)
      {user, socket_for(user)}
    end
  end

  test "simultaneous joins and leaves leave exactly the people who stayed", ctx do
    stayers = members(ctx, 10)
    leavers = members(ctx, 10)
    newcomers = members(ctx, 10)

    joined_first =
      race(for {user, socket} <- stayers ++ leavers, do: fn -> {user, join(ctx, socket)} end)

    eventually(fn ->
      present(ctx) == Enum.sort(Enum.map(stayers ++ leavers, &elem(&1, 0)))
    end)

    leaving = for {user, _} <- leavers, do: Enum.find(joined_first, &(elem(&1, 0) == user))

    race(
      Enum.map(leaving, fn {_user, joined} -> fn -> leave(joined) end end) ++
        Enum.map(newcomers, fn {_user, socket} -> fn -> join(ctx, socket) end end)
    )

    expected = Enum.sort(Enum.map(stayers ++ newcomers, &elem(&1, 0)))
    eventually(fn -> present(ctx) == expected end)
    assert present(ctx) == expected
  end

  test "the same user joining from two sockets at once appears once", ctx do
    user = user_id()
    member_fixture(ctx.group, user, :member)
    first = socket_for(user)
    second = socket_for(user)

    race([fn -> join(ctx, first) end, fn -> join(ctx, second) end])

    eventually(fn -> present(ctx) == [user] end)
    assert present(ctx) == [user]
  end
end
