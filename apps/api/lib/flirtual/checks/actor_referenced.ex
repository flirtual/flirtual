defmodule Flirtual.Checks.ActorReferenced do
  @moduledoc """
  Whether the user id in the `argument` option is the actor's. For an action under
  `/users/{id}` that only ever acts on its actor.
  """
  use Ash.Policy.SimpleCheck

  alias Flirtual.Accounts.User

  @impl true
  def describe(options), do: "#{options[:argument]} names the actor"

  @impl true
  def match?(%User{id: id}, %{subject: %{arguments: arguments}}, options),
    do: Map.get(arguments, options[:argument]) == id

  def match?(_actor, _context, _options), do: false
end
