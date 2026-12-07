defmodule FlirtualWeb.UnsubscribeTest do
  @moduledoc "The one-click unsubscribe link in marketing emails, which needs no sign-in."
  use ExUnit.Case, async: false

  import Phoenix.ConnTest

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Accounts.EmailNotifications
  alias Flirtual.Repo
  alias Flirtual.Test.Accounts, as: Fixtures

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    :ok
  end

  defp unsubscribe(token), do: build_conn() |> post("/v1/unsubscribe", %{token: token})

  defp newsletter?(user),
    do: Ash.get!(EmailNotifications, user.id, authorize?: false).newsletter

  # Bug: the token unsubscribing someone else, or nobody; or a token that isn't a UUID crashing.
  test "a token turns off its own user's emails, and only theirs" do
    [user, other] = for _ <- 1..2, do: Fixtures.user!(unsubscribe_token: Ecto.UUID.generate())

    assert json_response(unsubscribe(user.unsubscribe_token), 200) == %{"success" => true}
    assert json_response(unsubscribe("not a token"), 200) == %{"success" => false}
    assert {newsletter?(user), newsletter?(other)} == {false, true}
  end
end
