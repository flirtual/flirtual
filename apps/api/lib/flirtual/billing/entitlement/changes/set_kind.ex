defmodule Flirtual.Billing.Entitlement.Changes.SetKind do
  @moduledoc "A recurring plan is bought as a subscription, any other as a one-time purchase."
  use Ash.Resource.Change

  alias Flirtual.Data.Plan

  @impl true
  def change(changeset, _options, _context) do
    case Plan.get(Ash.Changeset.get_attribute(changeset, :plan_id)) do
      %Plan{recurring: true} ->
        Ash.Changeset.force_change_attribute(changeset, :kind, :subscription)

      %Plan{} ->
        Ash.Changeset.force_change_attribute(changeset, :kind, :one_time)

      nil ->
        Ash.Changeset.add_error(changeset, field: :plan_id, message: "is not a plan")
    end
  end
end
