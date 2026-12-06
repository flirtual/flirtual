defmodule Flirtual.Accounts.Changes.LimitSignUps do
  @moduledoc """
  Three accounts an hour from each network (`Flirtual.RateLimiter.per_ip/2`'s address). Only
  an account made counts, so a form refused for a typo doesn't use one up.
  """
  use Ash.Resource.Change

  @limit 3
  @window :timer.hours(1)

  @impl true
  def change(changeset, _options, _context) do
    bucket = "sign_up?ip=" <> Flirtual.IpAddress.normalize(changeset.context[:ip])

    changeset
    |> Ash.Changeset.before_action(fn changeset ->
      case ExRated.inspect_bucket(bucket, @window, @limit) do
        {_, 0, _, _, _} ->
          Ash.Changeset.add_error(changeset, AshRateLimiter.LimitExceeded.exception([]))

        _ ->
          changeset
      end
    end)
    |> Ash.Changeset.after_transaction(fn
      _changeset, {:ok, _} = result ->
        ExRated.check_rate(bucket, @window, @limit)
        result

      _changeset, result ->
        result
    end)
  end
end
