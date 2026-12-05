defmodule Flirtual.Profiles.Changes.Prompts do
  @moduledoc """
  Replaces a profile's prompt answers with the `prompts` argument, in its order, then checks
  the answers against flagged words once the transaction commits.
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    prompts =
      changeset
      |> Ash.Changeset.get_argument(:prompts)
      |> List.wrap()
      |> Enum.with_index(fn prompt, order -> Map.put(prompt, :order, order) end)

    changeset
    |> Ash.Changeset.manage_relationship(:prompts, prompts,
      type: :direct_control,
      on_match: {:update, :update},
      on_no_match: {:create, :create},
      on_missing: {:destroy, :destroy}
    )
    |> Ash.Changeset.after_transaction(fn
      _changeset, {:ok, profile} ->
        text = Enum.map_join(prompts, " ", & &1.response)
        :ok = Flirtual.Flag.check_flags(profile.user_id, text)
        {:ok, profile}

      _changeset, error ->
        error
    end)
  end
end
