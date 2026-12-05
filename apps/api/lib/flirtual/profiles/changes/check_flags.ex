defmodule Flirtual.Profiles.Changes.CheckFlags do
  @moduledoc """
  Checks what a profile change wrote against moderation's flagged words, hashes and countries,
  after the transaction, since a hit may notify Discord. Fields left unchanged aren't checked.
  """
  use Ash.Resource.Change

  alias Flirtual.Flag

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
    Ash.Changeset.after_transaction(changeset, fn
      changeset, {:ok, profile} ->
        :ok = Flag.check_profile_flags(changeset.data, changed(changeset, profile))
        {:ok, profile}

      _changeset, error ->
        error
    end)
  end

  defp changed(changeset, profile) do
    Map.new(@fields, fn field ->
      {field,
       if(Ash.Changeset.changing_attribute?(changeset, field), do: Map.fetch!(profile, field))}
    end)
  end
end
