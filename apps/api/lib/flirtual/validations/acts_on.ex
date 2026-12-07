defmodule Flirtual.Validations.ActsOn do
  @moduledoc """
  Whose record the actor is changing: `whose: :own` when the record's `owner` attribute (`:id`
  by default) is the actor's id, `whose: :others` when it is someone else's. Without an actor,
  as in a background job, neither holds. Used as a `where:` condition, so one action can do
  what each case needs, such as recording a moderator's removal but not an owner's deletion.
  """
  use Ash.Resource.Validation

  @impl true
  def init(options) do
    if options[:whose] in [:own, :others],
      do: {:ok, options},
      else: {:error, "whose must be :own or :others"}
  end

  @impl true
  def validate(changeset, options, %{actor: %{id: actor_id}}) do
    own? = Map.get(changeset.data, Keyword.get(options, :owner, :id)) == actor_id

    if own? == (options[:whose] == :own),
      do: :ok,
      else:
        {:error, message: "acts on #{if own?, do: "their own", else: "someone else's"} record"}
  end

  def validate(_changeset, _options, _context),
    do: {:error, message: "has no actor"}

  @impl true
  def describe(options),
    do: [message: "the actor acts on %{whose}", vars: [whose: options[:whose]]]
end
