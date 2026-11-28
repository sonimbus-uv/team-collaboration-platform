defmodule Core.Concurrency.PermissionRaceTest do
  use Core.ConcurrencyCase

  alias Core.Community

  setup do
    admin = user_id()
    moderator = user_id()
    group = track(group_fixture(admin))
    member_fixture(group, moderator, :moderator)
    %{admin: admin, moderator: moderator, group: group}
  end

  defp operate(ctx, revoked) do
    Stream.repeatedly(fn ->
      revoked_before = :atomics.get(revoked, 1) == 1
      result = Community.create_invitation(ctx.group.id, ctx.moderator, %{})
      {revoked_before, result}
    end)
    |> Stream.take_while(fn {revoked_before, _result} -> not revoked_before end)
    |> Enum.to_list()
  end

  defp operate_after(ctx, revoked, extra) do
    attempts = operate(ctx, revoked)

    after_attempts =
      for _ <- 1..extra, do: Community.create_invitation(ctx.group.id, ctx.moderator, %{})

    {attempts, after_attempts}
  end

  test "after a demotion returns, the demoted user is never authorized again", ctx do
    revoked = :atomics.new(1, [])

    [{attempts, after_attempts}, :ok] =
      race([
        fn -> operate_after(ctx, revoked, 30) end,
        fn ->
          Process.sleep(20)

          assert {:ok, _member} =
                   Community.change_role(ctx.group.id, ctx.admin, ctx.moderator, "member")

          :atomics.put(revoked, 1, 1)
          :ok
        end
      ])

    assert Enum.any?(attempts, fn {_, result} -> match?({:ok, _}, result) end)
    assert Enum.all?(after_attempts, &match?({:error, :forbidden}, &1))
  end

  test "after a permission is switched off, nobody with that role keeps it", ctx do
    revoked = :atomics.new(1, [])

    [{attempts, after_attempts}, :ok] =
      race([
        fn -> operate_after(ctx, revoked, 30) end,
        fn ->
          Process.sleep(20)

          assert {:ok, _} =
                   Community.update_role_permissions(ctx.group.id, ctx.admin, "moderator", %{
                     "invite_members" => false
                   })

          :atomics.put(revoked, 1, 1)
          :ok
        end
      ])

    assert Enum.any?(attempts, fn {_, result} -> match?({:ok, _}, result) end)
    assert Enum.all?(after_attempts, &match?({:error, :forbidden}, &1))
  end

  test "promotions and demotions racing keep a consistent role and permission set", ctx do
    results =
      race(
        for i <- 1..20 do
          fn ->
            role = if rem(i, 2) == 0, do: "admin", else: "member"
            Community.change_role(ctx.group.id, ctx.admin, ctx.moderator, role)
          end
        end
      )

    assert Enum.all?(results, &match?({:ok, _}, &1))

    {:ok, _group, role} = Community.get_group_for_member(ctx.group.id, ctx.moderator)
    allowed? = match?({:ok, _}, Community.create_invitation(ctx.group.id, ctx.moderator, %{}))
    assert allowed? == role in [:moderator, :admin]
  end
end
