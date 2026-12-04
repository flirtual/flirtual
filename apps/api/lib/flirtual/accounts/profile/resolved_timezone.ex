defmodule Flirtual.Accounts.Profile.ResolvedTimezone do
  @moduledoc "The stored timezone, with a retired alias resolved to the zone it now names."
  use Ash.Resource.Calculation

  @impl true
  def load(_query, _options, _context), do: [:stored_timezone]

  @impl true
  def calculate(profiles, _options, _context) do
    Enum.map(profiles, fn
      %{stored_timezone: nil} -> nil
      %{stored_timezone: timezone} -> Flirtual.Timezones.resolve(timezone) || timezone
    end)
  end
end
