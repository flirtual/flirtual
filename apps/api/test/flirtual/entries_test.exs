defmodule Flirtual.EntriesTest do
  @moduledoc "How profiles store `packages/data` entries: by id, in display order."
  use ExUnit.Case, async: false

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{LegacyShortUUID, Repo}
  alias Flirtual.Data.{Gender, Interest, Kink}
  alias Flirtual.Profiles.{Profile, ProfilePreferences}
  alias Flirtual.Test.Accounts, as: Fixtures

  setup do
    :ok = Sandbox.checkout(Repo)
    %{profile_id: Fixtures.user!().id}
  end

  defp entries(module, count), do: module.all() |> Enum.take(count)

  defp reload(resource, id), do: Ash.get!(resource, id, authorize?: false)

  defp update(resource, id, input) do
    resource
    |> reload(id)
    |> Ash.Changeset.for_update(:update, input, authorize?: false)
  end

  defp ids(entries), do: Enum.map(entries, & &1.id)

  # Bug: entries kept in the order they were given, rather than the data's.
  test "entries survive a round trip, in display order", %{profile_id: profile_id} do
    [first, second] = entries(Interest, 2)

    Profile |> update(profile_id, %{interests: [second.id, first.id]}) |> Ash.update!()

    assert ids(reload(Profile, profile_id).interests) == [first.id, second.id]
  end

  # Bug: a row failing to load, or keeping an id, once the data drops an entry it holds.
  test "an id the data doesn't have is dropped when loaded", %{profile_id: profile_id} do
    [gender] = entries(Gender, 1)

    Repo.query!(
      "update profiles set genders = array[$1, 'gone'] where user_id = $2",
      [gender.id, profile_id |> LegacyShortUUID.decode!() |> Ecto.UUID.dump!()]
    )

    assert ids(reload(Profile, profile_id).genders) == [gender.id]
  end

  # Bug: a kink saved as a gender, or an id nothing has.
  test "an id of another type, or of none, is refused", %{profile_id: profile_id} do
    [kink] = entries(Kink, 1)

    for id <- [kink.id, "2222222222222222222222"] do
      refute update(Profile, profile_id, %{genders: [id]}).valid?
    end
  end

  # Bug: preferences saved with no gender to look for, or more than three.
  test "preferences take their genders by id, at least one and at most three",
       %{profile_id: profile_id} do
    [gender] = entries(Gender, 1)

    ProfilePreferences |> update(profile_id, %{genders: [gender.id]}) |> Ash.update!()
    assert ids(reload(ProfilePreferences, profile_id).genders) == [gender.id]

    for genders <- [[], ids(entries(Gender, 4))] do
      refute update(ProfilePreferences, profile_id, %{genders: genders}).valid?
    end
  end
end
