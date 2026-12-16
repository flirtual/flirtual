defmodule Flirtual.Search.Profile.OwnDocument do
  @moduledoc "Passes when the actor asks for their own search document."
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_options), do: "actor asks for their own document"

  @impl true
  def match?(%Flirtual.Accounts.User{id: id}, %{subject: %{arguments: %{user_id: id}}}, _options),
    do: true

  def match?(_, _, _), do: false
end
