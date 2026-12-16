defmodule Flirtual.Moderation.Changes.NormalizeCountryFlag do
  @moduledoc "A country flag is a country's id, in lowercase, from `Flirtual.Data.Country`."
  use Ash.Resource.Change

  alias Flirtual.Data.Country

  @impl true
  def change(changeset, _options, _context) do
    with :country <- Ash.Changeset.get_attribute(changeset, :type),
         flag when not is_nil(flag) <- Ash.Changeset.get_attribute(changeset, :flag) do
      id = flag |> to_string() |> String.downcase()

      if Country.get(id),
        do: Ash.Changeset.change_attribute(changeset, :flag, id),
        else: Ash.Changeset.add_error(changeset, field: :flag, message: "is not a country")
    else
      _ -> changeset
    end
  end
end
