defmodule Flirtual.Support.Ticket.SignedIn do
  @moduledoc "Passes when someone is signed in, so a visitor skips the per-user rate limit."
  use Ash.Resource.Validation

  @impl true
  def supports(_options), do: [Ash.ActionInput]

  @impl true
  def validate(_input, _options, %{actor: %Flirtual.Accounts.User{}}), do: :ok
  def validate(_input, _options, _context), do: {:error, "not signed in"}
end
