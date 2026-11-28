defmodule Core.Concurrency.InvitationRaceTest do
  use Core.ConcurrencyCase

  import Ecto.Query

  alias Core.Community
  alias Core.Community.{Invitation, Member}

  setup do
    owner = user_id()
    group = track(group_fixture(owner))
    %{owner: owner, group: group}
  end

  defp members(group),
    do: Repo.aggregate(from(m in Member, where: m.group_id == ^group.id), :count)

  test "more people than slots: exactly max_uses join and the rest are rejected", ctx do
    invitation = invitation_fixture(ctx.group, ctx.owner, %{"max_uses" => 3})

    results =
      race(for _ <- 1..10, do: fn -> Community.join_group(invitation.code, user_id()) end)

    assert Enum.count(results, &match?({:ok, :joined, _group, :member}, &1)) == 3
    assert Enum.count(results, &match?({:error, :invalid_invitation}, &1)) == 7
    assert members(ctx.group) == 1 + 3
    assert Repo.get!(Invitation, invitation.id).uses == 3
  end

  test "the last slot goes to exactly one of two people", ctx do
    invitation = invitation_fixture(ctx.group, ctx.owner, %{"max_uses" => 1})

    results = race(for _ <- 1..2, do: fn -> Community.join_group(invitation.code, user_id()) end)

    assert [{:error, :invalid_invitation}, {:ok, :joined, _, :member}] =
             Enum.sort_by(results, &elem(&1, 0))

    assert members(ctx.group) == 2
  end

  test "the same person twice at once joins once and spends one use", ctx do
    invitation = invitation_fixture(ctx.group, ctx.owner, %{"max_uses" => 5})
    user = user_id()

    results = race(for _ <- 1..2, do: fn -> Community.join_group(invitation.code, user) end)

    assert Enum.count(results, &match?({:ok, :joined, _, :member}, &1)) == 1
    assert Enum.count(results, &match?({:ok, :already_member, _, _}, &1)) == 1
    assert members(ctx.group) == 2
    assert Repo.get!(Invitation, invitation.id).uses == 1
  end

  test "revoking while people join never lets anyone in afterwards", ctx do
    invitation = invitation_fixture(ctx.group, ctx.owner, %{"max_uses" => 100})

    joiners = for _ <- 1..20, do: fn -> Community.join_group(invitation.code, user_id()) end
    revoker = fn -> Community.revoke_invitation(ctx.group.id, ctx.owner, invitation.id) end

    race([revoker | joiners])

    joined_after = members(ctx.group)

    assert {:error, :invalid_invitation} = Community.join_group(invitation.code, user_id())
    assert members(ctx.group) == joined_after
  end
end
