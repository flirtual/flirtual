defmodule Flirtual.Accounts.SignInPlacesTest do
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

  # Catches: moderators shown only countries, others shown someone's regions or exact last
  # activity, or the day hidden.
  test "who sees someone's regions and when they were last active" do
    active_at = ~U[2026-12-01 13:45:00Z]
    user = user!(exact_active_at: active_at, status: :visible, regions: ["Ontario, CA"])

    viewers = %{
      self: user,
      other: user!(),
      moderator: user!(tags: [:moderator]),
      admin: user!(tags: [:moderator, :admin])
    }

    seen =
      Map.new(viewers, fn {name, viewer} ->
        {:ok, read} = Accounts.get_user(user.id, actor: viewer, load: [:active_at])

        {name,
         Enum.map([:active_at, :exact_active_at, :regions], fn field ->
           case Map.fetch!(read, field) do
             %Ash.ForbiddenField{} -> :hidden
             value -> value
           end
         end)}
      end)

    day = ~U[2026-12-01 00:00:00Z]

    assert seen == %{
             self: [day, active_at, :hidden],
             other: [day, :hidden, :hidden],
             moderator: [day, active_at, ["Ontario, CA"]],
             admin: [day, active_at, ["Ontario, CA"]]
           }
  end

  # Catches: platforms rebuilt from logins, so they disappear when logins are pruned, or a
  # failed sign-in counted.
  test "a successful sign-in's platform goes first and outlasts the login" do
    user = user!()

    for {platform, status} <- [
          {"web", :successful},
          {"ios", :successful},
          {"android", :failed},
          {"web", :successful}
        ] do
      {:ok, _} =
        Accounts.record_login(%{user_id: user.id, status: status},
          context: %{platform: platform}
        )
    end

    Login |> Ash.read!(authorize?: false) |> Enum.each(&Ash.destroy!(&1, authorize?: false))

    assert Ash.get!(Flirtual.Accounts.User, user.id, authorize?: false).platforms == [
             "web",
             "ios"
           ]
  end
end
