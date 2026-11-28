defmodule Core.Concurrency.MessageRaceTest do
  use Core.ConcurrencyCase

  alias Core.Messaging

  @moduletag :scylla

  setup_all do
    Core.ScyllaHelpers.await_scylla!()
  end

  setup do
    owner = user_id()
    group = track(group_fixture(owner))
    channel = channel_fixture(group, owner)

    {:ok, message, :created} =
      Messaging.create_message(channel, group, owner, %{
        "client_message_id" => Ecto.UUID.generate(),
        "content" => "original"
      })

    %{owner: owner, group: group, channel: channel, message: message}
  end

  defp history(ctx), do: Messaging.list_messages(ctx.channel, %{}, ctx.owner)

  test "two simultaneous edits both succeed and one of them stays", ctx do
    results =
      race(
        for text <- ["version A", "version B"] do
          fn ->
            Messaging.edit_message(ctx.channel, ctx.group, ctx.owner, ctx.message.id, %{
              "content" => text
            })
          end
        end
      )

    assert Enum.all?(results, &match?({:ok, _}, &1))
    {:ok, %{messages: [stored]}} = history(ctx)
    assert stored.content in ["version A", "version B"]
    assert stored.edited_at
  end

  test "many users reacting with the same emoji are all counted exactly once", ctx do
    users = for _ <- 1..12, do: user_id()

    results =
      race(
        for user <- users do
          fn -> Messaging.toggle_reaction(ctx.channel, ctx.group, user, ctx.message.id, "👍") end
        end
      )

    assert Enum.all?(results, &match?({:ok, %{active: true}}, &1))
    {:ok, %{messages: [stored]}} = history(ctx)
    assert [%{emoji: "👍", count: 12}] = stored.reactions
  end

  test "users toggling repeatedly at once end with exactly the reactions that were applied",
       ctx do
    users = for _ <- 1..8, do: user_id()

    results =
      race(
        for user <- users do
          fn ->
            outcomes =
              for _ <- 1..3 do
                Messaging.toggle_reaction(ctx.channel, ctx.group, user, ctx.message.id, "🔥")
              end

            {user, outcomes}
          end
        end
      )

    for {_user, outcomes} <- results, outcome <- outcomes do
      assert match?({:ok, _}, outcome) or outcome == {:error, :unavailable}
    end

    still_on =
      Enum.count(results, fn {_user, outcomes} ->
        outcomes |> Enum.count(&match?({:ok, _}, &1)) |> rem(2) == 1
      end)

    {:ok, %{messages: [stored]}} = history(ctx)
    counted = Enum.sum(for %{count: count} <- stored.reactions, do: count)
    assert counted == still_on
  end

  test "edit, delete and reactions at once: the message ends deleted and takes no more reactions",
       ctx do
    editor = fn ->
      Messaging.edit_message(ctx.channel, ctx.group, ctx.owner, ctx.message.id, %{
        "content" => "editado"
      })
    end

    deleter = fn ->
      Messaging.delete_message(ctx.channel, ctx.group, ctx.owner, :admin, ctx.message.id)
    end

    reactors =
      for _ <- 1..5 do
        user = user_id()
        fn -> Messaging.toggle_reaction(ctx.channel, ctx.group, user, ctx.message.id, "👍") end
      end

    race([editor, deleter | reactors])

    assert {:ok, %{messages: [%{deleted: true, content: nil}]}} = history(ctx)

    assert {:error, _reason} =
             Messaging.toggle_reaction(ctx.channel, ctx.group, user_id(), ctx.message.id, "👍")
  end
end
