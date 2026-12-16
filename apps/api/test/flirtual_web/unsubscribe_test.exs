defmodule FlirtualWeb.UnsubscribeTest do
  @moduledoc "The one-click unsubscribe link in marketing emails, which needs no sign-in."
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Phoenix.ConnTest

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Accounts.EmailNotifications
  alias Flirtual.Repo
  alias Flirtual.Test.Accounts, as: Fixtures

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    Process.put(:oban_testing, :manual)
    :ok
  end

  defp unsubscribe(token), do: build_conn() |> post("/v1/unsubscribe", %{token: token})

  defp newsletter?(user),
    do: Ash.get!(EmailNotifications, user.id, authorize?: false).newsletter

  # Bug: the token unsubscribing someone else, or nobody; a token that isn't a UUID crashing; or
  # Listmonk never hearing of it, so the newsletter keeps coming.
  test "a token turns off its own user's emails, and only theirs, Listmonk's too" do
    [user, other] = for _ <- 1..2, do: Fixtures.user!(unsubscribe_token: Ecto.UUID.generate())

    assert json_response(unsubscribe(user.unsubscribe_token), 200) == %{"success" => true}
    assert json_response(unsubscribe("not a token"), 200) == %{"success" => false}
    assert {newsletter?(user), newsletter?(other)} == {false, true}

    assert [%{args: %{"payload" => %{"user_id" => user_id}}}] =
             all_enqueued(worker: AshOban.Signals.Worker, args: %{"listener" => "sync_listmonk"})

    assert user_id == Flirtual.LegacyShortUUID.decode!(user.id)
  end
end
