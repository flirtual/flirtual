defmodule Flirtual.Media.Image.Checks.SharesWorld do
  @moduledoc """
  Passes for a subscriber with an image of their own taken in the world they browse, while
  VRChat features are on.
  """
  use Ash.Policy.SimpleCheck

  require Ash.Query

  alias Flirtual.Accounts.User
  alias Flirtual.Billing.Entitlement
  alias Flirtual.Features
  alias Flirtual.Media.Image

  @impl true
  def describe(_options), do: "actor subscribes and has an image of their own in the world"

  @impl true
  def match?(%User{} = actor, %{subject: %Ash.Query{arguments: %{world_id: world_id}}}, _options) do
    Features.vrchat?() and Entitlement.premium?(actor.entitlements) and
      Image
      |> Ash.Query.filter(world_id == ^world_id and profile_id == ^actor.id)
      |> Ash.exists?(authorize?: false)
  end

  def match?(_, _, _), do: false
end
