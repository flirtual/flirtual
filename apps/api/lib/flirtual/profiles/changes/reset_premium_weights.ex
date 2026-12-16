defmodule Flirtual.Profiles.Changes.ResetPremiumWeights do
  @moduledoc "Puts the profile's Premium-only custom weights back to their defaults."
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Profiles.CustomWeights

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, profile ->
      CustomWeights
      |> Ash.Query.filter(profile_id == ^profile.user_id)
      |> Ash.bulk_update(:reset_premium, %{},
        authorize?: false,
        strategy: [:atomic, :stream],
        return_errors?: true
      )
      |> case do
        %Ash.BulkResult{status: :success} -> {:ok, profile}
        %Ash.BulkResult{errors: errors} -> {:error, errors}
      end
    end)
  end
end
