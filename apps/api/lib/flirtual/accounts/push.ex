defmodule Flirtual.Accounts.Push do
  @moduledoc "The push notifications a user is sent, each queued as a `Flirtual.ObanWorkers.Push` job."
  use Gettext, backend: Flirtual.Gettext

  alias Flirtual.Accounts.User
  alias Flirtual.Brand

  defp load(user, fields), do: Ash.load!(user, fields, lazy?: true, authorize?: false)

  defp locale(user), do: load(user, [:locale]).locale

  def deliver(%User{} = user, :daily_profiles_ready, reset_at) do
    language = locale(user)

    Gettext.with_locale(language, fn ->
      %{
        "user_id" => user.id,
        # "title" => "Your daily profiles are ready!",
        "title" => dgettext("notifications", "daily_profiles_ready"),
        # "We've worked our matchmaking magic on a fresh batch of profiles just for you. Tap to check them out!",
        "message" => dgettext("notifications", "daily_profiles_ready_message"),
        "url" => Brand.app_url("browse"),
        "daily_profiles_ready_notification" => true
      }
      |> Flirtual.ObanWorkers.Push.new(
        scheduled_at: DateTime.add(reset_at, 6 * 60 * 60),
        unique: [timestamp: :scheduled_at]
      )
      |> Oban.insert()
    end)
  end

  def deliver(%User{} = user, :new_match, options) do
    language = locale(user)

    Gettext.with_locale(language, fn ->
      conversation_id = Keyword.fetch!(options, :conversation_id)
      match_kind = Keyword.fetch!(options, :match_kind)

      target_display_name =
        options
        |> Keyword.fetch!(:target_user)
        |> load([:display_name])
        |> Map.fetch!(:display_name)

      %{
        "user_id" => user.id,
        "title" =>
          if(match_kind == :love,
            do: dgettext("notifications", "its_a_match"),
            else: dgettext("notifications", "its_a_match_homie")
          ),
        "message" =>
          if(match_kind == :love,
            do: dgettext("notifications", "liked_you", name: target_display_name),
            else: dgettext("notifications", "homied_you", name: target_display_name)
          ),
        "url" => Brand.app_url("matches/" <> conversation_id),
        "match_notification" => true
      }
      |> Flirtual.ObanWorkers.Push.new(unique: [period: 60 * 60, states: :successful])
      |> Oban.insert()
    end)
  end

  def deliver(%User{} = user, :like_digest, options) do
    language = locale(user)

    Gettext.with_locale(language, fn ->
      like_count = Keyword.fetch!(options, :like_count)
      is_premium? = load(user, [:premium]).premium

      %{
        "user_id" => user.id,
        "title" =>
          dngettext("notifications", "someone_liked_you", "x_people_liked_you", like_count, %{
            count: like_count
          }),
        "message" =>
          if(is_premium?,
            # do: "See who likes you and match.",
            do: dgettext("notifications", "see_who_likes_you_and_match"),
            # else: "Browse profiles to see if it's a match."
            else: dgettext("notifications", "browse_profiles_to_see_if_its_a_match")
          ),
        "url" => if(is_premium?, do: Brand.app_url("likes"), else: Brand.app_url("browse"))
      }
      |> Flirtual.ObanWorkers.Push.new(priority: 2, unique: [period: 60 * 60 * 24 * 6])
      |> Oban.insert()
    end)
  end

  def deliver(%User{} = user, :deletion_reminder, days: days) do
    language = locale(user)

    Gettext.with_locale(language, fn ->
      {title, message} = get_reminder(days)

      %{
        "user_id" => user.id,
        "title" => title,
        "message" => message,
        "url" => Brand.app_url("browse")
      }
      |> Flirtual.ObanWorkers.Push.new()
      |> Oban.insert()
    end)
  end

  defp get_reminder(670) do
    {
      dgettext("notifications", "deletion_reminder_670.push_title"),
      dgettext("notifications", "deletion_reminder_670.push_message")
    }
  end

  defp get_reminder(700) do
    {
      dgettext("notifications", "deletion_reminder_700.push_title"),
      dgettext("notifications", "deletion_reminder_700.push_message")
    }
  end

  defp get_reminder(723) do
    {
      dgettext("notifications", "deletion_reminder_723.push_title"),
      dgettext("notifications", "deletion_reminder_723.push_message")
    }
  end
end
