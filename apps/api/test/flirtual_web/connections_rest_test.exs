defmodule FlirtualWeb.ConnectionsRestTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Plug.Conn

  require Ash.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Connections, Repo}
  alias Flirtual.Connections.Connection
  alias Flirtual.Matchmaking.LikesAndPasses
  alias Flirtual.Test.Accounts

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    %{user: insert_user("user"), other: insert_user("other")}
  end

  test "the owner unlinks a connection by id: else the settings page can't remove one",
       %{user: user} do
    id = link(user, :discord)

    assert user |> delete_connection(id) |> response(204)
    assert [] = connections(user)
  end

  test "a match, who sees the connection, can't unlink it over REST: else a match removes your connection",
       %{user: user, other: other} do
    respond(user, other)
    respond(other, user)
    id = link(user, :discord)

    assert other |> delete_connection(id) |> response(403)
    assert [_] = connections(user)
  end

  test "a refusal reaches the app as its code: else it shows a generic error, or a 500",
       %{} do
    user = insert_user("nomail", email: nil)
    id = link(user, :meta)

    assert %{"errors" => [%{"code" => "connection_email_required"}]} =
             user |> delete_connection(id) |> json_response(400)
  end

  # Jobs stay queued: a session's activity reindexes the user for search, which these bare
  # users don't have the rows for.
  defp delete_connection(user, id) do
    session = Accounts.session!(user)

    Oban.Testing.with_testing_mode(:manual, fn ->
      build_conn()
      |> init_test_session(user_token: session.token)
      |> put_req_header("accept", "application/json")
      |> delete("/api/rest/connections/#{id}")
    end)
  end

  defp link(user, type) do
    {:ok, :linked} =
      Connections.link_connection(type, %{uid: "#{type}-1", display_name: "name"}, actor: user)

    [connection] = connections(user)
    connection.id
  end

  defp connections(user) do
    Connection
    |> Ash.Query.filter(user_id == ^user.id)
    |> Ash.read!(authorize?: false)
  end

  defp respond(from, to) do
    Ash.Seed.seed!(LikesAndPasses, %{
      profile_id: from.id,
      target_id: to.id,
      type: :like,
      kind: :love
    })
  end

  defp insert_user(name, attrs \\ []) do
    Accounts.user!(
      [
        email: "#{name}@connections-rest.test",
        slug: "connectionsrest#{name}",
        status: :visible,
        password_hash: "x"
      ] ++ attrs
    )
  end
end
