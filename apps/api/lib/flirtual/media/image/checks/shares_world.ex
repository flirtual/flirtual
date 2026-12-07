defmodule Flirtual.Media.Image.Checks.SharesWorld do
  @moduledoc """
  Passes for a subscriber with an image of their own taken in the world they browse, while
  VRChat features are on.
  """
  use Ash.Policy.SimpleCheck

  import Ecto.Query

  alias Flirtual.Billing.Entitlement
  alias Flirtual.{Features, Repo}
  alias Flirtual.Accounts.User

  @impl true
  def describe(_options), do: "actor subscribes and has an image of their own in the world"

  @impl true
  def match?(%User{} = actor, %{subject: %Ash.Query{arguments: %{world_id: world_id}}}, _options) do
    Features.vrchat?() and Entitlement.premium?(actor.entitlements) and
      "profile_images"
      |> where([image], image.world_id == ^world_id)
      |> where([image], image.profile_id == type(^actor.id, Flirtual.LegacyShortUUID))
      |> Repo.exists?()
  end

  def match?(_, _, _), do: false
end
