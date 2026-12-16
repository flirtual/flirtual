defmodule Flirtual.Profiles.ProfileReference do
  @moduledoc """
  A profile named in a path: by its user's id or its slug. A slug is never 22 characters
  (`Flirtual.Profiles.Validations.Slug`), so it can't be read as an id.
  """
  use Ash.Type.NewType,
    subtype_of: :union,
    constraints: [
      types: [
        id: [type: Flirtual.LegacyShortUUID],
        slug: [type: :string, constraints: [max_length: 21]]
      ]
    ]
end
