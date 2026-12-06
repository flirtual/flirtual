defmodule Flirtual.Accounts.Actions.Relationship do
  @moduledoc """
  Where the actor stands with another user: whether either blocked or matched the other, how
  the actor answered them, and how far apart they are. Whether they liked the actor is only
  told to Premium users.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Billing.Entitlement
  alias Flirtual.User.Relationship

  @impl true
  def run(input, _options, %{actor: %Flirtual.User{} = actor}) do
    relationship = Relationship.get(actor.id, Ash.ActionInput.get_argument(input, :id))

    {:ok,
     relationship
     |> Map.take([
       :blocked,
       :matched,
       :conversation_id,
       :type,
       :kind,
       :prefers_my_gender,
       :time_diff,
       :distance
     ])
     |> Map.put(
       :liked_me,
       if(Entitlement.premium?(actor.entitlements), do: relationship.liked_me)
     )}
  end
end
