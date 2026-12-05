defmodule Flirtual.Billing.Errors do
  @moduledoc "Billing's errors, each shown to the client in its own words."

  defmodule ExistingSubscription do
    @moduledoc "Promotional Premium was refused: the user already has Premium."
    use Splode.Error, fields: [], class: :invalid

    def message(_), do: "The user already has Premium"
  end

  defmodule NotPromotional do
    @moduledoc "Nothing to revoke: the user has no promotional Premium."
    use Splode.Error, fields: [], class: :invalid

    def message(_), do: "The user has no promotional Premium"
  end

  defmodule PaymentsBanned do
    @moduledoc "Checkout was refused: the user may not make payments."
    use Splode.Error, fields: [], class: :forbidden

    def message(_), do: "Checkout isn't available"
  end

  defmodule PlanNotAvailable do
    @moduledoc "Checkout was refused: the plan doesn't exist or can't be bought."
    use Splode.Error, fields: [], class: :invalid

    def message(_), do: "That plan isn't available"
  end

  defmodule ProviderUnavailable do
    @moduledoc "Chargebee or RevenueCat didn't answer as expected."
    use Splode.Error, fields: [:provider, :reason], class: :unknown

    def message(error), do: "#{error.provider} is unavailable: #{inspect(error.reason)}"
  end

  defmodule RateLimited do
    @moduledoc "Too many reconciles in a short time."
    use Splode.Error, fields: [], class: :invalid

    def message(_), do: "Too many requests; try again later"
  end
end

for {error, status, code} <- [
      {Flirtual.Billing.Errors.ExistingSubscription, 409, "existing_subscription"},
      {Flirtual.Billing.Errors.NotPromotional, 409, "not_promotional"},
      {Flirtual.Billing.Errors.PaymentsBanned, 403, "checkout_not_available"},
      {Flirtual.Billing.Errors.PlanNotAvailable, 400, "plan_not_available"},
      {Flirtual.Billing.Errors.RateLimited, 429, "reconcile_rate_limit"}
    ] do
  defimpl AshRest.ToRestError, for: error do
    @status status
    @code code

    def to_rest_error(error) do
      %AshRest.Error{status: @status, code: @code, message: Exception.message(error), fields: []}
    end
  end
end
