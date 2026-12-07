defmodule Flirtual.Checks.ActorReferenced do
  @moduledoc """
  Whether the `Flirtual.Accounts.UserReference` in the `argument` option names the actor: `me`,
  or their own id. For an action under `/users/{id}` that only ever acts on its actor.
  """
  use Ash.Policy.SimpleCheck

  alias Flirtual.Accounts.User

  @impl true
  def describe(options), do: "#{options[:argument]} names the actor"

  @impl true
  def match?(%User{id: id}, %{subject: %{arguments: arguments}}, options) do
    case Map.get(arguments, options[:argument]) do
      %Ash.Union{type: :me} -> true
      %Ash.Union{type: :id, value: ^id} -> true
      _reference -> false
    end
  end

  def match?(_actor, _context, _options), do: false
end
