defmodule Flirtual.RateLimiter do
  @moduledoc """
  The backend for `AshRateLimiter`: ExRated's buckets, held on each node, which the
  controllers' own limits use too. An action's limit is declared on its resource:

      rate_limit do
        backend Flirtual.RateLimiter
        action :create, limit: 5, per: :timer.hours(24), key: &Flirtual.RateLimiter.per_actor/2
      end
  """
  @behaviour AshRateLimiter.Backend

  @impl true
  def hit(key, window_ms, limit) do
    case ExRated.check_rate(key, window_ms, limit) do
      {:ok, count} -> {:allow, count}
      {:error, count} -> {:deny, count}
    end
  end

  @doc "One bucket per action and network: the request's IP address, its IPv6 ones by /48."
  def per_ip(subject, context) do
    AshRateLimiter.key_for_action(subject, context,
      include_actor_attributes: [],
      include_pk?: false
    ) <> "?ip=" <> Flirtual.IpAddress.normalize(context.ip)
  end

  @doc "One bucket per action and phone number, which the action takes as `phone_number`."
  def per_phone_number(subject, context) do
    input =
      case subject do
        %Ash.Changeset{} -> Ash.Changeset.get_argument(subject, :phone_number)
        %Ash.ActionInput{} -> Ash.ActionInput.get_argument(subject, :phone_number)
      end

    phone_number =
      case Flirtual.Phone.parse(input) do
        {:ok, phone_number} -> phone_number
        {:error, _} -> to_string(input)
      end

    AshRateLimiter.key_for_action(subject, context,
      include_actor_attributes: [],
      include_pk?: false
    ) <> "?phone_number=" <> phone_number
  end

  @doc "One bucket per action and actor."
  def per_actor(subject, context),
    do:
      AshRateLimiter.key_for_action(subject, context,
        include_actor_attributes: [:id],
        include_pk?: false
      )
end

defimpl AshRest.ToRestError, for: AshRateLimiter.LimitExceeded do
  def to_rest_error(%{action: :update_geolocation}) do
    %AshRest.Error{
      status: 429,
      code: "geolocation_rate_limit",
      message: "You can only update your location 3 times a week"
    }
  end

  def to_rest_error(_error) do
    %AshRest.Error{
      status: 429,
      code: "rate_limited",
      message: "Too many tries; try again later"
    }
  end
end
