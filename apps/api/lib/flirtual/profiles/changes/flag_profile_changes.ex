defmodule Flirtual.Profiles.Changes.FlagProfileChanges do
  @moduledoc """
  Flags what a profile change wrote that matches moderation's flagged words, hashes or countries,
  in the same transaction: a hit records its event and queues its Discord webhook with the save.
  Fields left unchanged aren't checked.
  """
  use Ash.Resource.Change

  alias Flirtual.Moderation.Screening

  @fields [
    :display_name,
    :biography,
    :vrchat,
    :vrchat_name,
    :discord,
    :facetime,
    :custom_interests,
    :country
  ]

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn changeset, profile ->
      with :ok <- Screening.check_profile_flags(changeset.data, changed(changeset, profile)),
           do: {:ok, profile}
    end)
  end

  defp changed(changeset, profile) do
    Map.new(@fields, fn field ->
      {field,
       if(Ash.Changeset.changing_attribute?(changeset, field), do: Map.fetch!(profile, field))}
    end)
  end
end
