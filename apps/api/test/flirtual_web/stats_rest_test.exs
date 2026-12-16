defmodule FlirtualWeb.StatsRestTest do
  @moduledoc "The analytics stats over HTTP, which only admins may read."
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts
  import Phoenix.ConnTest

  alias Ecto.Adapters.SQL.Sandbox

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Flirtual.Repo)
    Sandbox.mode(Flirtual.Repo, {:shared, self()})

    saved = Application.get_env(:flirtual, :local_uploads?)
    on_exit(fn -> Application.put_env(:flirtual, :local_uploads?, saved) end)
    # No bucket to read, so an admin gets as far as finding it unavailable.
    Application.put_env(:flirtual, :local_uploads?, true)
    :ok
  end

  defp get_as(user, path) do
    build_conn() |> init_test_session(user_token: session!(user).token) |> get(path)
  end

  # Catches: the stats readable by anyone signed in, as every route's default would have it.
  test "only an admin may read them" do
    [user, admin] = [user!(), user!(tags: [:admin])]

    assert {get_as(user, "/v2/stats").status, get_as(user, "/v2/stats/signups").status,
            get_as(admin, "/v2/stats").status} == {403, 403, 503}
  end

  # Catches: an error's message sent with the bread crumbs Splode puts in front of it, which
  # name the resources and actions it passed through.
  test "an error's message reaches the client without its bread crumbs" do
    assert json_response(get_as(user!(tags: [:admin]), "/v2/stats"), 503) == %{
             "errors" => [
               %{"code" => "stats_unavailable", "message" => "stats_unavailable", "fields" => []}
             ]
           }
  end
end
