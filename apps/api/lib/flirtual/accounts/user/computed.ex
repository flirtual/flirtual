defmodule Flirtual.Accounts.User.Computed do
  @moduledoc """
  User fields computed in Elixir, from data outside the users table. Field policies decide who
  gets each one; this only computes it, the same for everyone.
  """
  use Ash.Resource.Calculation

  alias Flirtual.{Accounts, LegacyShortUUID, Moderation, Talkjs}
  alias Flirtual.Moderation.{AgeVerification, Appeal}

  @impl true
  def load(_query, options, _context) do
    case options[:field] do
      :age -> [:born_at]
      # `banned_at` is for moderators; the user still learns of their own ban.
      :ban -> [:exact_banned_at]
      _ -> []
    end
  end

  @impl true
  def calculate(users, options, _context),
    do: Enum.map(users, &compute(options[:field], &1))

  defp compute(:age, %{born_at: nil}), do: nil
  defp compute(:age, user), do: Flirtual.Utilities.get_years_since(user.born_at)

  defp compute(:talkjs_id, user), do: LegacyShortUUID.decode!(user.id)
  defp compute(:talkjs_token, user), do: Talkjs.new_user_token(user.id)

  defp compute(:ban, %{exact_banned_at: nil}), do: nil

  defp compute(:ban, user) do
    event = Moderation.get_active_event!(user.id, :banned, authorize?: false)

    %{
      at: user.exact_banned_at,
      reason_id: event && event.reason_id,
      message: event && event.message,
      automatic: !!(event && event.automatic),
      verification_required:
        !!(event && event.reason_id == "underage") and not AgeVerification.passed?(user.id),
      appealed: !!(event && Appeal.appealed?(user.id, event.id))
    }
  end

  defp compute(:login_regions, user), do: locations(user.id, :region)
  defp compute(:login_countries, user), do: locations(user.id, :country)

  defp compute(:age_verifications, user),
    do: AgeVerification.completed_by_provider(user.id)

  defp locations(user_id, precision) do
    location = if precision == :region, do: :ip_region, else: :ip_country
    user_id |> Accounts.login_locations!(precision) |> Enum.map(&Map.fetch!(&1, location))
  end
end
