defmodule Flirtual.Checks.ActorAcknowledged do
  @moduledoc """
  Passes when the actor, a signed-in `Flirtual.Accounts.User`, has no moderator message waiting
  to be acknowledged; refuses one who has with `WarningUnacknowledged`, which the app answers by
  showing the warning.
  """
  use Ash.Policy.Check

  alias Flirtual.Accounts.User
  alias Flirtual.Moderation.Errors.WarningUnacknowledged

  @impl true
  def type, do: :simple

  @impl true
  def describe(_options), do: "actor has acknowledged every moderator message"

  @impl true
  def strict_check(%User{moderator_message: nil}, _authorizer, _options), do: {:ok, true}

  def strict_check(%User{}, _authorizer, _options),
    do: {:error, WarningUnacknowledged.exception([])}

  def strict_check(_actor, _authorizer, _options), do: {:ok, false}
end
