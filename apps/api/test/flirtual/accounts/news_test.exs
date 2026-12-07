defmodule Flirtual.Accounts.NewsTest do
  @moduledoc "Announcing news to users (`Accounts.add_news`), which staff run from a console."
  use ExUnit.Case, async: false

  require Ash.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Accounts, Repo}
  alias Flirtual.Accounts.User
  alias Flirtual.Test.Accounts, as: Fixtures

  setup do
    :ok = Sandbox.checkout(Repo)
    :ok
  end

  # Bug: news shown twice to someone who already has it, earlier news lost, or news reaching
  # someone it wasn't sent to.
  test "reaches whoever it's sent to, once, after what they have" do
    [unread, read, other] = [
      Fixtures.user!(news: ["older"]),
      Fixtures.user!(news: ["launch", "older"]),
      Fixtures.user!()
    ]

    User
    |> Ash.Query.filter(id in ^[unread.id, read.id])
    |> Accounts.add_news!("launch")

    assert Enum.map([unread, read, other], &Fixtures.reload!(&1).news) ==
             [["older", "launch"], ["launch", "older"], []]
  end

  # Bug: anyone announcing whatever they like to themselves.
  test "isn't for users to send themselves" do
    user = Fixtures.user!()

    assert {:error, %Ash.Error.Forbidden{}} =
             user
             |> Ash.Changeset.for_update(:add_news, %{news: "launch"}, actor: user)
             |> Ash.update()
  end
end
