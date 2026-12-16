defmodule Flirtual.Accounts.StatusTest do
  @moduledoc "The status a user's account and profile call for (`Accounts.recompute_status`)."
  use ExUnit.Case, async: false

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Accounts, Repo}
  alias Flirtual.Test.Accounts, as: Fixtures

  setup do
    :ok = Sandbox.checkout(Repo)
    :ok
  end

  @onboarded %{
    born_at: ~D[2000-01-01],
    profile: %{genders: ["woman"], games: ["after_the_fall"], interests: ["3d_modeling"]},
    profile_preferences: %{genders: ["man"]}
  }

  @finished put_in(@onboarded.profile[:display_name], "Ash")
            |> put_in([:profile, :biography], String.duplicate("a long enough biography ", 3))

  @confirmed Map.put(@finished, :email_confirmed_at, ~U[2026-12-01 00:00:00Z])

  # Bug: a requirement dropped from a step, or a step reached without the one before.
  test "each status needs everything the one before it does, and its own" do
    for {name, fields, extra, expected} <- [
          {"bare", %{}, :no_image, :registered},
          {"pronouns only", put_in(@onboarded.profile.genders, ["she_her"]), :no_image,
           :registered},
          {"onboarded", @onboarded, :no_image, :onboarded},
          {"finished without an image", @finished, :no_image, :onboarded},
          {"finished", @finished, :image, :finished_profile},
          {"email confirmed", @confirmed, :image, :visible},
          {"phone confirmed", Map.put(@finished, :phone_confirmed_at, ~U[2026-12-01 00:00:00Z]),
           :image, :visible},
          {"deactivated", Map.put(@confirmed, :deactivated_at, ~U[2026-12-02 00:00:00Z]), :image,
           :finished_profile},
          {"deleted", Map.put(@confirmed, :deleted_at, ~U[2026-12-02 00:00:00Z]), :image,
           :finished_profile},
          {"banned", @confirmed, :banned, :finished_profile}
        ] do
      user = fields |> Map.to_list() |> Fixtures.user!()
      if extra in [:image, :banned], do: Flirtual.Test.Media.image(profile_id: user.id)
      user = if extra == :banned, do: Fixtures.ban!(user), else: user

      assert {name, Accounts.recompute_status!(user).status} == {name, expected}
    end
  end
end
