defmodule Flirtual.Catalog.Config.UserCount do
  @moduledoc """
  How many accounts exist, counted at most hourly on each node: every app start fetches the
  config, and counting every user each time would be most of its cost.
  """
  alias Flirtual.Accounts.User

  @ttl :timer.hours(1)

  def get do
    now = System.monotonic_time(:millisecond)

    case :persistent_term.get(__MODULE__, nil) do
      {count, counted_at} when now - counted_at < @ttl ->
        count

      _stale ->
        count = Ash.count!(User, authorize?: false)
        :persistent_term.put(__MODULE__, {count, now})
        count
    end
  end
end
