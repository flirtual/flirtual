defmodule Flirtual.Profiles.Changes.CheckFlags do
  @moduledoc """
  Checks what a profile change wrote against moderation's flagged words, hashes and countries,
  after the transaction, since a hit may notify Discord. Fields left unchanged aren't checked.
  """
  use Ash.Resource.Change

  alias Flirtual.Flag
  alias Flirtual.User.Profile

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
        :ok = Flag.check_profile_flags(previous(changeset.data), changed(changeset, profile))
        {:ok, profile}

      _changeset, error ->
        error
    end)
  end

  # Moderation's checks compare against the profile as `Flirtual.User.Profile` holds it.
  defp previous(data) do
    %Profile{
      user_id: data.user_id,
      display_name: data.display_name,
      biography: data.biography,
      discord: data.discord,
      country: data.country && %{id: data.country}
    }
  end

  defp changed(changeset, profile) do
    Map.new(@fields, fn field ->
      {field,
       if(Ash.Changeset.changing_attribute?(changeset, field), do: Map.fetch!(profile, field))}
    end)
  end
end
