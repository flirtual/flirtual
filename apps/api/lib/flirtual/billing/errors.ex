defmodule Flirtual.Billing.Errors do
  @moduledoc "Billing's errors, each shown to the client in its own words."

  defmodule ExistingSubscription do
    @moduledoc "Promotional Premium was refused: the user already has Premium."
    @derive {AshRest.ToRestError, status: 409, code: "existing_subscription"}
    use Splode.Error, fields: [], class: :invalid

    def message(_), do: "The user already has Premium"
  end

  defmodule NotPromotional do
    @moduledoc "Nothing to revoke: the user has no promotional Premium."
    @derive {AshRest.ToRestError, status: 409, code: "not_promotional"}
    use Splode.Error, fields: [], class: :invalid

    def message(_), do: "The user has no promotional Premium"
  end

  defmodule PaymentsBanned do
    @moduledoc "Checkout was refused: the user may not make payments."
    @derive {AshRest.ToRestError, status: 403, code: "checkout_not_available"}
    use Splode.Error, fields: [], class: :forbidden

    def message(_), do: "Checkout isn't available"
  end

  defmodule PlanNotAvailable do
    @moduledoc "Checkout was refused: the plan doesn't exist or can't be bought."
    @derive {AshRest.ToRestError, status: 400, code: "plan_not_available"}
    use Splode.Error, fields: [], class: :invalid

    def message(_), do: "That plan isn't available"
  end

  defmodule ProviderUnavailable do
    @moduledoc "Chargebee or RevenueCat didn't answer as expected."
    use Splode.Error, fields: [:provider, :reason, :retry_after], class: :unknown

    @default_retry_after 60
    @max_retry_after 3600

    def message(error), do: "#{error.provider} is unavailable: #{inspect(error.reason)}"

    @doc "A store's 429, waiting as long as its `Retry-After` value asks, within an hour."
    def rate_limited(provider, retry_after) do
      seconds =
        case retry_after && Integer.parse(retry_after) do
          {seconds, _} when seconds > 0 -> min(seconds, @max_retry_after)
          _ -> @default_retry_after
        end

      exception(provider: provider, reason: :rate_limited, retry_after: seconds)
    end
  end
end
