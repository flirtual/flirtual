defmodule Flirtual.Profiles.ProfileReference do
  @moduledoc """
  A profile named in a path: by its user's id, its slug, or `me` for the signed-in user's. A
  slug is never 22 characters (`Flirtual.Profiles.Validations.Slug`), so it can't be read as an
  id, and never `me`, which is too short for one.
  """
  use Ash.Type.NewType,
    subtype_of: :union,
    constraints: [
      types: [
        me: [type: :atom, constraints: [one_of: [:me]]],
        id: [type: Flirtual.LegacyShortUUID],
        slug: [type: :string, constraints: [max_length: 21]]
      ]
    ]
end
