defmodule Flirtual.Billing.Customer.SyncChargebeeCustomer do
  @moduledoc "Brings the Chargebee customer's email and locale up to date with the user's."
  use Ash.Resource.ManualUpdate

  alias Flirtual.Billing.Chargebee

  @impl true
  def update(changeset, _options, _context) do
    if Chargebee.stores() == [] do
      {:ok, changeset.data}
    else
      customer = Ash.load!(changeset.data, :preferences, authorize?: false)
      with :ok <- Chargebee.update_customer(customer), do: {:ok, changeset.data}
    end
  end
end
