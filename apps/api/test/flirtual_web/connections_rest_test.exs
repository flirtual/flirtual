defmodule FlirtualWeb.ConnectionsRestTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Connections, Repo, User, Users}
  alias Flirtual.Test.Accounts
  alias Flirtual.User.Profile.LikesAndPasses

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
    assert [] = Repo.all(Ecto.assoc(user, :connections))
  end

  test "a match, who sees the connection, can't unlink it over REST: else a match removes your connection",
       %{user: user, other: other} do
    respond(user, other)
    respond(other, user)
    id = link(user, :discord)

    assert other |> delete_connection(id) |> response(403)
    assert [_] = Repo.all(Ecto.assoc(user, :connections))
  end

  test "a refusal reaches the app as its code: else it shows a generic error, or a 500",
       %{user: user} do
    {:ok, user} = user |> Ecto.Changeset.change(email: nil) |> Repo.update()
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

    [connection] = Repo.all(Ecto.assoc(user, :connections))
    connection.id
  end

  defp respond(%User{id: profile_id}, %User{id: target_id}) do
    Repo.insert!(%LikesAndPasses{
      profile_id: profile_id,
      target_id: target_id,
      type: :like,
      kind: :love
    })
  end

  defp insert_user(name) do
    user =
      Repo.insert!(%User{
        email: "#{name}@connections-rest.test",
        slug: "connectionsrest#{name}",
        status: :visible,
        password_hash: "x"
      })

    Repo.insert_all(Flirtual.User.Profile, [
      %{user_id: user.id, updated_at: DateTime.truncate(DateTime.utc_now(), :second)}
    ])

    Users.get(user.id, [])
  end
end
