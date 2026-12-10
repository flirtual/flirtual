defmodule Flirtual.Accounts.User.Status do
  @moduledoc """
  The status a user's account and profile call for, each needing the one before: `registered`,
  `onboarded` (the basics matchmaking needs), `finished_profile` (enough for others to see),
  then `visible` (their contact confirmed, and nothing hiding them).
  """
  alias Flirtual.Features
  alias Flirtual.Profiles.Tags

  @doc "What it reads of the user: their profile, its images and its preferences."
  def load, do: [profile: [:images, :preferences]]

  def of(user) do
    cond do
      visible?(user) -> :visible
      finished_profile?(user) -> :finished_profile
      onboarded?(user) -> :onboarded
      true -> :registered
    end
  end

  defp onboarded?(%{profile: nil}), do: false

  defp onboarded?(%{profile: profile} = user) do
    not is_nil(user.born_at) and
      Tags.reject_pronouns(profile.genders) != [] and
      (not Features.vr_tags?() or profile.games != []) and
      profile.interests ++
        if(Features.custom_interests?(), do: profile.custom_interests, else: []) != [] and
      profile.preferences.genders != []
  end

  defp finished_profile?(%{profile: profile} = user) do
    onboarded?(user) and
      not is_nil(profile.display_name) and
      not is_nil(profile.biography) and String.length(profile.biography) >= 48 and
      profile.images != []
  end

  defp visible?(user) do
    finished_profile?(user) and
      (not is_nil(user.email_confirmed_at) or not is_nil(user.phone_confirmed_at)) and
      is_nil(user.banned_at) and
      is_nil(user.auto_shadowbanned_at) and
      is_nil(user.indef_shadowbanned_at) and
      is_nil(user.warn_shadowbanned_at) and
      is_nil(user.deactivated_at) and
      is_nil(user.deleted_at)
  end
end
