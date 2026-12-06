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
end
