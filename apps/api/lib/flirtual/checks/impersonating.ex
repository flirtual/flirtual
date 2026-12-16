defmodule Flirtual.Checks.Impersonating do
  @moduledoc "Passes when the request's session is an admin acting as its user (`sudoer_id`)."
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_options), do: "an admin is acting as the actor"

  @impl true
  def match?(_actor, %{subject: %{context: %{session: %{sudoer_id: sudoer_id}}}}, _options),
    do: is_binary(sudoer_id)

  def match?(_, _, _), do: false
end
