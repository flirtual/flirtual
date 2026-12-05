defmodule Flirtual.Billing do
  @moduledoc "What a user has paid for, as Ash resources."
  use Ash.Domain, otp_app: :flirtual, backwards_compatible_interface?: false

  resources do
    resource Flirtual.Billing.Entitlement
  end
end
