defmodule Flirtual.Checks.ActorActive do
  @moduledoc """
  Passes when the actor, a signed-in `Flirtual.Accounts.User`, hasn't deactivated their
  account; refuses one who has with `AccountDeactivated`, so the app can say why.
  """
  use Ash.Policy.Check

  alias Flirtual.Accounts.Errors.AccountDeactivated
  alias Flirtual.Accounts.User

  @impl true
  def type, do: :simple

  @impl true
  def describe(_options), do: "actor's account is active"

  @impl true
  def strict_check(%User{deactivated_at: nil}, _authorizer, _options), do: {:ok, true}
  def strict_check(%User{}, _authorizer, _options), do: {:error, AccountDeactivated.exception([])}
  def strict_check(_actor, _authorizer, _options), do: {:ok, false}
end
