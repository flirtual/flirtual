defmodule Flirtual.Accounts.UserReference do
  @moduledoc "A user named in a path: by id, or `me` for the signed-in user."
  use Ash.Type.NewType,
    subtype_of: :union,
    constraints: [
      types: [
        me: [type: :atom, constraints: [one_of: [:me]]],
        id: [type: Flirtual.LegacyShortUUID]
      ]
    ]
end
