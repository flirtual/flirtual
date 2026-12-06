defmodule Flirtual.Accounts.Changes.SetOrigin do
  @moduledoc """
  Sets `ip_address`, `ip_region` and `platform` from where the action's context says the
  request came from (`ip`, `region`, `platform`, as `FlirtualWeb.Utilities.origin/1` gives them).
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, context) do
    Ash.Changeset.force_change_attributes(changeset, %{
      ip_address: context.source_context[:ip],
      ip_region: context.source_context[:region],
      platform: context.source_context[:platform]
    })
  end
end
