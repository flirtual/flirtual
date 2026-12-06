defmodule Flirtual.Accounts.User.Computed do
  @moduledoc """
  User fields computed in Elixir, from data outside the users table or from who is asking. Field
  policies decide who gets each one; this only computes it.
  """
  use Ash.Resource.Calculation

  alias Flirtual.{Accounts, LegacyShortUUID, Moderation, Talkjs}
  alias Flirtual.Moderation.{AgeVerification, Appeal}

  @impl true
  def load(_query, options, _context) do
    case options[:field] do
      :age -> [:born_at]
      :active_at -> [:exact_active_at]
      # `banned_at` is for moderators; the user still learns of their own ban.
      :ban -> [:exact_banned_at]
      _ -> []
    end
  end

  @impl true
  def calculate(users, options, context),
    do: Enum.map(users, &compute(options[:field], &1, context.actor))

  defp compute(:age, %{born_at: nil}, _actor), do: nil
  defp compute(:age, user, _actor), do: Flirtual.Utilities.get_years_since(user.born_at)

  # Others see the day someone was last active, not the moment.
  defp compute(:active_at, %{exact_active_at: nil}, _actor), do: nil

  defp compute(:active_at, user, actor) do
    if user.id == actor.id or :moderator in actor.tags,
      do: user.exact_active_at,
      else: DateTime.new!(DateTime.to_date(user.exact_active_at), ~T[00:00:00])
  end

  defp compute(:talkjs_id, user, _actor), do: LegacyShortUUID.decode!(user.id)
  defp compute(:talkjs_token, user, _actor), do: Talkjs.new_user_token(user.id)

  defp compute(:ban, %{exact_banned_at: nil}, _actor), do: nil

  defp compute(:ban, user, _actor) do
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

  # Admins see regions, moderators only countries; nobody else, nor a read without an actor.
  defp compute(:login_locations, _user, nil), do: nil

  defp compute(:login_locations, user, actor) do
    cond do
      :admin in actor.tags -> locations(user.id, :region)
      :moderator in actor.tags -> locations(user.id, :country)
      true -> nil
    end
  end

  defp compute(:age_verifications, user, _actor),
    do: AgeVerification.completed_by_provider(user.id)

  defp locations(user_id, precision) do
    location = if precision == :region, do: :ip_region, else: :ip_country
    user_id |> Accounts.login_locations!(precision) |> Enum.map(&Map.fetch!(&1, location))
  end
end
