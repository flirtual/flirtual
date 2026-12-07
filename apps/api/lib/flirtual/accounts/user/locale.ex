defmodule Flirtual.Accounts.User.Locale do
  @moduledoc "The locale the user reads in: their language while the app ships it, else the default."
  use Ash.Resource.Calculation

  alias Flirtual.Data.Locale

  @impl true
  def load(_query, _options, _context), do: [preferences: [:language]]

  @impl true
  def calculate(users, _options, _context) do
    Enum.map(users, fn
      %{preferences: %{language: %Locale{enabled: true, id: id}}} -> id
      _ -> Locale.default().id
    end)
  end
end
