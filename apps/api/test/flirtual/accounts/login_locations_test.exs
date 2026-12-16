defmodule Flirtual.Accounts.LoginLocationsTest do
  @moduledoc "Where moderators see an account signed in from."
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Accounts, Repo}
  alias Flirtual.Accounts.Login

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    :ok
  end

  defp login!(user, ip_region, status, minutes_ago) do
    Ash.Seed.seed!(Login, %{
      user_id: user.id,
      status: status,
      ip_region: ip_region,
      created_at: DateTime.add(DateTime.utc_now(:second), -minutes_ago, :minute)
    })
  end

  # Catches: a place listed once per sign-in, out of order, from a failed attempt or someone
  # else's, or as a region where only the country was asked for.
  test "each place once, most recent first, at the precision asked" do
    user = user!()
    login!(user, "Ontario, CA", :successful, 50)
    login!(user, "Texas, US", :successful, 40)
    login!(user, "Ontario, CA", :successful, 30)
    login!(user, "Quebec, CA", :successful, 20)
    login!(user, "Bavaria, DE", :failed, 10)
    login!(user, "Unknown", :successful, 5)
    login!(user!(), "Kent, GB", :successful, 1)

    regions = user.id |> Accounts.login_locations!(:region) |> Enum.map(& &1.ip_region)
    countries = user.id |> Accounts.login_locations!(:country) |> Enum.map(& &1.ip_country)

    assert {regions, countries} == {["Quebec, CA", "Ontario, CA", "Texas, US"], ["CA", "US"]}
  end

  # Catches: moderators shown the regions only admins see, anyone else shown where someone signs
  # in from or the moment they were last active, or the day kept from them.
  test "who sees where an account signs in from, and when it was last active" do
    active_at = ~U[2026-12-01 13:45:00Z]
    user = user!(exact_active_at: active_at, status: :visible)
    login!(user, "Ontario, CA", :successful, 5)

    viewers = %{
      self: user,
      other: user!(),
      moderator: user!(tags: [:moderator]),
      admin: user!(tags: [:moderator, :admin])
    }

    seen =
      Map.new(viewers, fn {name, viewer} ->
        {:ok, read} =
          Accounts.get_user(user.id,
            actor: viewer,
            load: [:active_at, :login_regions, :login_countries]
          )

        {name,
         Enum.map([:active_at, :exact_active_at, :login_regions, :login_countries], fn field ->
           case Map.fetch!(read, field) do
             %Ash.ForbiddenField{} -> :hidden
             value -> value
           end
         end)}
      end)

    day = ~U[2026-12-01 00:00:00Z]

    assert seen == %{
             self: [day, active_at, :hidden, :hidden],
             other: [day, :hidden, :hidden, :hidden],
             moderator: [day, active_at, :hidden, ["CA"]],
             admin: [day, active_at, ["Ontario, CA"], ["CA"]]
           }
  end
end
