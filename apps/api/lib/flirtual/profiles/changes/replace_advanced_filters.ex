defmodule Flirtual.Profiles.Changes.ReplaceAdvancedFilters do
  @moduledoc """
  Replaces a profile's advanced filters with the `advanced_filters` argument. Filters in a
  category whose feature is off are left as stored and ignored in the argument, so a save can
  neither refuse nor drop filters the person can no longer see.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Errors.InvalidInput
  alias Flirtual.Profiles.AdvancedFilter
  alias Flirtual.Profiles.AdvancedFilter, as: Categories

  @impl true
  def change(changeset, _options, context) do
    enabled = Categories.enabled_categories()

    filters =
      changeset
      |> Ash.Changeset.get_argument(:advanced_filters)
      |> List.wrap()
      |> Enum.filter(&(&1.category in enabled))
      |> Enum.uniq_by(&{&1.kind, &1.category, &1.value})

    too_many =
      filters
      |> Enum.frequencies_by(& &1.kind)
      |> Enum.any?(fn {_, count} -> count > Categories.max_per_kind() end)

    if too_many do
      Ash.Changeset.add_error(
        changeset,
        InvalidInput.exception(
          field: :advanced_filters,
          code: :advanced_filters_too_many
        )
      )
    else
      Ash.Changeset.after_action(changeset, &replace(&1, &2, filters, enabled, context))
    end
  end

  defp replace(_changeset, profile, filters, enabled, context) do
    options = [actor: context.actor, authorize?: false, return_errors?: true]

    with %Ash.BulkResult{status: :success} <-
           AdvancedFilter
           |> Ash.Query.filter(profile_id == ^profile.user_id and category in ^enabled)
           |> Ash.bulk_destroy(:destroy, %{}, options),
         %Ash.BulkResult{status: :success} <-
           Ash.bulk_create(
             Enum.map(filters, &Map.put(&1, :profile_id, profile.user_id)),
             AdvancedFilter,
             :create,
             Keyword.put(options, :stop_on_error?, true)
           ) do
      {:ok, profile}
    else
      %Ash.BulkResult{errors: errors} -> {:error, errors}
    end
  end
end
