defmodule Flirtual.Moderation.UserSearchTest do
  @moduledoc "What the moderators' user search finds, and in what order."
  use ExUnit.Case, async: false

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Moderation.Standing
  alias Flirtual.Repo
  alias Flirtual.Test.Accounts, as: Fixtures

  setup do
    :ok = Sandbox.checkout(Repo)

    days_ago = &(DateTime.utc_now() |> DateTime.add(-&1, :day) |> DateTime.truncate(:second))

    alice =
      Fixtures.user!(
        slug: "searchalice",
        created_at: days_ago.(3),
        born_at: ~D[1990-05-04],
        tags: [:verified],
        phone_number: "+14155550123",
        previous_phone_number: "+14155550199",
        profile: %{display_name: "Alice Wonder", biography: "loves tea and cats", country: "ca"}
      )

    bob =
      Fixtures.user!(
        slug: "searchbob",
        created_at: days_ago.(2),
        profile: %{display_name: "Bobby"}
      )

    carol =
      Fixtures.user!(
        slug: "searchcarol",
        created_at: days_ago.(4),
        premium: true,
        profile: %{display_name: "Bob"}
      )

    Ash.Seed.seed!(Flirtual.Connections.Connection, %{
      user_id: bob.id,
      type: :discord,
      uid: "4815162342",
      display_name: "TheBuilder"
    })

    Ash.Seed.seed!(Flirtual.Profiles.Prompt, %{
      profile_id: carol.id,
      prompt: "album_on_repeat",
      response: "anything about chess",
      order: 0
    })

    Ash.Seed.update!(carol, %{regions: ["Bavaria, DE"]})

    moderator = Fixtures.user!(slug: "moderator", tags: [:moderator])

    %{moderator: moderator, slugs: Map.new([alice, bob, carol], &{&1.id, &1.profile.slug}), alice: alice}
  end

  defp search(arguments, %{moderator: moderator, slugs: slugs}) do
    {:ok, %{ids: ids, has_more: has_more}} =
      Standing
      |> Ash.ActionInput.for_action(:search, arguments, actor: moderator)
      |> Ash.run_action()

    {Enum.map(ids, &Map.get(slugs, &1, :moderator)), has_more}
  end

  # Each row catches its own lost rule: a field no longer searched, a wildcard taken literally, a
  # comma's terms not each looked for in biographies, a date or country not filtering, a tag or
  # Premium filter ignored, the order or the page wrong.
  @cases [
    {%{search: "WONDER"}, {["searchalice"], false}},
    {%{search: "a?ice w"}, {["searchalice"], false}},
    {%{search: "search*ob"}, {["searchbob"], false}},
    {%{search: "builder"}, {["searchbob"], false}},
    {%{search: "4815162342"}, {["searchbob"], false}},
    {%{search: "+14155550123"}, {["searchalice"], false}},
    {%{search: "*5550199"}, {["searchalice"], false}},
    {%{search: "chess"}, {["searchcarol"], false}},
    {%{search: "cats,tea"}, {["searchalice"], false}},
    {%{search: "1990-05-04"}, {["searchalice"], false}},
    {%{search: "ca"}, {["searchalice"], false}},
    {%{search: "DE"}, {["searchcarol"], false}},
    {%{tags: ["verified"]}, {["searchalice"], false}},
    {%{tags: ["promotional_premium"]}, {["searchcarol"], false}},
    {%{search: "bob"}, {["searchbob", "searchcarol"], false}},
    {%{search: "bob", sort: :similarity}, {["searchcarol", "searchbob"], false}},
    {%{search: "search", order: :asc, limit: 2}, {["searchcarol", "searchalice"], true}},
    {%{search: "search", order: :asc, limit: 2, offset: 2}, {["searchbob"], false}}
  ]

  for {arguments, expected} <- @cases do
    test "#{inspect(arguments)} finds #{inspect(expected)}", context do
      assert search(unquote(Macro.escape(arguments)), context) == unquote(Macro.escape(expected))
    end
  end

  test "an id finds its user", %{alice: alice} = context do
    assert search(%{search: alice.id}, context) == {["searchalice"], false}
  end
end
