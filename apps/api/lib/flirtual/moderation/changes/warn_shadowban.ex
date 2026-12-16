defmodule Flirtual.Moderation.Changes.WarnShadowban do
  @moduledoc "A warning with `shadowban` hides the user until they acknowledge it."
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    if Ash.Changeset.get_argument(changeset, :shadowban),
      do:
        Ash.Changeset.change_attribute(
          changeset,
          :warn_shadowbanned_at,
          Flirtual.Moderation.Standing.now()
        ),
      else: changeset
  end
end
