defmodule Flirtual.Test.Media do
  @moduledoc "Users and images for media tests, written straight to the database."

  alias Flirtual.Media.Image

  @doc "A user with a profile, reloaded as an actor; `tags` makes them a moderator."
  def user(name, tags \\ []) do
    Flirtual.Test.Accounts.user!(
      email: "#{name}@media.test",
      slug: "mediatest#{name}",
      status: :visible,
      tags: tags
    )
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
