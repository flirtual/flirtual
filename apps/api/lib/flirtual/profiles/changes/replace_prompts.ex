defmodule Flirtual.Profiles.Changes.ReplacePrompts do
  @moduledoc """
  Replaces a profile's prompt answers with the `prompts` argument, in its order, then flags
  answers that match flagged words in the same transaction.
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    prompts =
      changeset
      |> Ash.Changeset.get_argument(:prompts)
      |> List.wrap()
      |> Enum.reject(&is_nil(&1[:response]))
      |> Enum.with_index(fn prompt, order -> Map.put(prompt, :order, order) end)

    changeset
    |> Ash.Changeset.manage_relationship(:prompts, prompts,
      type: :direct_control,
      on_match: {:update, :update},
      on_no_match: {:create, :create},
      on_missing: {:destroy, :destroy}
    )
    |> Ash.Changeset.after_action(fn _changeset, profile ->
      text = Enum.map_join(prompts, " ", & &1.response)

      with :ok <- Flirtual.Moderation.Screening.check_flags(profile.user_id, text),
           do: {:ok, profile}
    end)
  end
end
