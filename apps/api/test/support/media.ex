defmodule Flirtual.Test.Media do
  @moduledoc "Users and images for media tests, written straight to the database."

  alias Flirtual.{Repo, User, Users}
  alias Flirtual.Media.Image

  @doc "A user with a profile, reloaded as an actor; `tags` makes them a moderator."
  def user(name, tags \\ []) do
    user =
      Repo.insert!(%User{
        email: "#{name}@media.test",
        slug: "mediatest#{name}",
        status: :visible,
        tags: tags
      })

    Repo.insert_all(Flirtual.User.Profile, [
      %{user_id: user.id, updated_at: DateTime.truncate(DateTime.utc_now(), :second)}
    ])

    Users.get(user.id)
  end

  @doc "An image row as processing and attaching would leave it; `attrs` overrides."
  def image(attrs) do
    Ash.Seed.seed!(
      Image,
      Map.merge(
        %{
          original_file: Ecto.UUID.generate(),
          external_id: Ecto.UUID.generate(),
          blur_id: Ecto.UUID.generate(),
          order: 0
        },
        Map.new(attrs)
      )
    )
  end
end
