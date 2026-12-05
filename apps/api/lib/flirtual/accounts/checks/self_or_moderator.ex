defmodule Flirtual.Accounts.Checks.SelfOrModerator do
  @moduledoc """
  Passes for rows owned by the actor, through `owner` (an attribute holding a user id), or for
  any row when the actor is a moderator.
  """
  use Ash.Policy.FilterCheck

  @impl true
  def describe(options), do: "the actor owns it through #{options[:owner]}, or is a moderator"

  @impl true
  def filter(%Flirtual.User{tags: tags} = actor, _authorizer, options) do
    if :moderator in tags,
      do: expr(true),
      else: expr(^ref(options[:owner]) == ^actor.id)
  end

  def filter(_, _, _), do: expr(false)
end
