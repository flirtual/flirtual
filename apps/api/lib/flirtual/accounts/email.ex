defmodule Flirtual.Accounts.Email do
  @moduledoc """
  The emails a user is sent, each queued as a `Flirtual.ObanWorkers.Email` job, except the ban
  email, sent before the ban commits.
  """
  use Gettext, backend: Flirtual.Gettext

  alias Flirtual.{Accounts, Brand, Features}
  alias Flirtual.Accounts.User
  alias Flirtual.Data.{BanReason, Locale}

  defp load(user, fields), do: Ash.load!(user, fields, lazy?: true, authorize?: false)

  defp locale(user), do: load(user, [:locale]).locale

  def deliver(%User{} = user, :suspended, %BanReason{} = reason, message) do
    language = locale(user)

    Gettext.with_locale(language, fn ->
      message = (message || ban_reason_details(reason, language)) |> Plug.HTML.html_escape()

      %{
        "user_id" => user.id,
        "reply_to" => "moderation",
        "subject" => dgettext("notifications", "suspended.subject"),
        "language" => language,
        "type" => "transactional",
        "kind" => "suspended",
        "body_text" => dgettext("notifications", "suspended.body_text", message: message),
        "body_html" => dgettext("notifications", "suspended.body_html", message: message)
      }
      |> Flirtual.ObanWorkers.Email.deliver_now()
    end)
  end

  # A ban without a message of its own shows the reason's, in the reader's locale (the default
  # locale's for the Discord post).
  def ban_reason_details(%BanReason{id: id}, locale) do
    locale = locale || Locale.default().id

    case BanReason.get(id, locale) do
      %BanReason{details: details} when is_binary(details) ->
        Flirtual.ICU.format(details, locale)

      %BanReason{} ->
        nil
    end
  end

  def deliver(%User{} = user, :confirm_email, token) do
    language = locale(user)

    Gettext.with_locale(language, fn ->
      action_url =
        Application.fetch_env!(:flirtual, :frontend_origin)
        |> URI.merge("/confirm-email")
        |> URI.append_query("=#{token}")
        |> URI.to_string()

      %{
        "user_id" => user.id,
        "subject" => dgettext("notifications", "confirm_email.subject"),
        "language" => language,
        "type" => "transactional",
        "kind" => "confirm_email",
        "action_url" => action_url,
        "body_text" =>
          dgettext("notifications", "confirm_email.body_text", action_url: action_url),
        "body_html" => """
        #{dgettext("notifications", "confirm_email.body_html", action_url: action_url)}

        <script type="application/ld+json">
        {
          "@context": "http://schema.org",
          "@type": "EmailMessage",
          "description": "#{dgettext("notifications", "confirm_email.subject")}",
          "potentialAction": {
            "@type": "ViewAction",
            "url": "#{action_url}",
            "name": "#{dgettext("notifications", "continue")}"
          },
          "publisher": {
            "@type": "Organization",
            "name": "#{Brand.name()}",
            "url": "#{URI.to_string(Application.fetch_env!(:flirtual, :frontend_origin))}"
          }
        }
        </script>
        """
      }
      |> Flirtual.ObanWorkers.Email.new()
      |> Oban.insert()
    end)
  end

  def deliver(%User{} = user, :reset_password, token) do
    language = locale(user)

    Gettext.with_locale(language, fn ->
      action_url =
        Application.fetch_env!(:flirtual, :frontend_origin)
        |> URI.merge("/forgot")
        # The token names the user, not their email; the form shows it for password managers.
        |> URI.append_query(URI.encode_query([{"", token}, {"email", user.email}]))
        |> URI.to_string()

      %{
        "user_id" => user.id,
        "subject" => dgettext("notifications", "reset_password.subject"),
        "language" => language,
        "type" => "transactional",
        "kind" => "reset_password",
        "action_url" => action_url,
        "body_text" =>
          dgettext("notifications", "reset_password.body_text", action_url: action_url),
        "body_html" => """
        #{dgettext("notifications", "reset_password.body_html", action_url: action_url)}

        <script type="application/ld+json">
        {
          "@context": "http://schema.org",
          "@type": "EmailMessage",
          "description": "#{dgettext("notifications", "reset_password.subject")}",
          "potentialAction": {
            "@type": "ViewAction",
            "url": "#{action_url}",
            "name": "#{dgettext("notifications", "continue")}"
          },
          "publisher": {
            "@type": "Organization",
            "name": "#{Brand.name()}",
            "url": "#{URI.to_string(Application.fetch_env!(:flirtual, :frontend_origin))}"
          }
        }
        </script>
        """
      }
      |> Flirtual.ObanWorkers.Email.new()
      |> Oban.insert()
    end)
  end

  def deliver(%User{} = user, :verification_code, code) do
    language = locale(user)

    Gettext.with_locale(language, fn ->
      %{
        "user_id" => user.id,
        "reply_to" => "security",
        "language" => language,
        "type" => "transactional",
        "kind" => "verification_code",
        "subject" => dgettext("notifications", "verification_code.subject", code: code),
        "body_text" => dgettext("notifications", "verification_code.body_text", code: code),
        "body_html" => dgettext("notifications", "verification_code.body_html", code: code)
      }
      |> Flirtual.ObanWorkers.Email.new()
      |> Oban.insert()
    end)
  end

  def deliver(%User{} = user, :new_match, options) do
    language = locale(user)

    Gettext.with_locale(language, fn ->
      conversation_id = Keyword.fetch!(options, :conversation_id)
      match_kind = Keyword.fetch!(options, :match_kind)

      target_user =
        options
        |> Keyword.fetch!(:target_user)
        |> load([:display_name, avatar_url: %{variant: "icon"}])

      target_thumbnail = target_user.avatar_url
      target_display_name = target_user.display_name |> Plug.HTML.html_escape()

      action_url =
        Application.fetch_env!(:flirtual, :frontend_origin)
        |> URI.merge("/matches/" <> conversation_id)
        |> URI.to_string()

      date_ideas? = Brand.get(:socials)[:discord] == "https://discord.gg/flirtual"

      %{
        "user_id" => user.id,
        "type" => "marketing",
        "kind" => "new_match",
        "subject" =>
          if(match_kind == :love,
            do: dgettext("notifications", "its_a_match"),
            else: dgettext("notifications", "its_a_match_homie")
          ),
        "action_url" => action_url,
        "body_text" => """
        #{if(match_kind == :love,
        do: dgettext("notifications", "liked_you", name: target_display_name),
        else: dgettext("notifications", "homied_you", name: target_display_name))}

        #{if(date_ideas?, do: dgettext("notifications", "new_match.looking_for_date_ideas") <> "\n\n")}#{action_url}
        """,
        "body_html" => """
        #{if(match_kind == :love,
        do: "<p>#{dgettext("notifications", "liked_you", name: target_display_name)}</p>",
        else: "<p>#{dgettext("notifications", "homied_you", name: target_display_name)}</p>")}

        #{if(date_ideas?, do: dgettext("notifications", "new_match.looking_for_date_ideas_html"))}

        <p>
          <a href="#{action_url}" class="btn" style="display: inline-block; padding: 12px 16px; font-size: 18px">
            <img src="#{target_thumbnail}" style="margin-right: 10px; width: 38px; height: 38px; border-radius: 50%; vertical-align: middle" />
            <span style="vertical-align: middle">#{dgettext("notifications", "message")}</span>
          </a>
        </p>

        <script type="application/ld+json">
        {
          "@context": "http://schema.org",
          "@type": "EmailMessage",
          "description": "#{dgettext("notifications", "send_them_a_message")}",
          "potentialAction": {
            "@type": "ViewAction",
            "url": "#{action_url}",
            "name": "#{dgettext("notifications", "message")}"
          },
          "publisher": {
            "@type": "Organization",
            "name": "#{Brand.name()}",
            "url": "#{URI.to_string(Application.fetch_env!(:flirtual, :frontend_origin))}"
          }
        }
        </script>
        """
      }
      |> Flirtual.ObanWorkers.Email.new(unique: [period: 60 * 60, states: :successful])
      |> Oban.insert()
    end)
  end

  def deliver(%User{} = user, :new_message, options) do
    user = load(user, [:locale, :display_name])

    Gettext.with_locale(user.locale, fn ->
      conversation_id = Keyword.fetch!(options, :conversation_id)

      sender =
        options
        |> Keyword.fetch!(:sender)
        |> load([:display_name, avatar_url: %{variant: "icon"}])

      sender_thumbnail = sender.avatar_url
      sender_name = sender.display_name
      sender_name_html = sender_name |> Plug.HTML.html_escape()
      name_html = user.display_name |> Plug.HTML.html_escape()

      action_url =
        Application.fetch_env!(:flirtual, :frontend_origin)
        |> URI.merge("/matches/" <> conversation_id)
        |> URI.to_string()

      %{
        "user_id" => user.id,
        "type" => "marketing",
        "kind" => "new_message",
        "subject" =>
          dgettext("notifications", "new_message.subject", name: sender_name, app: Brand.name()),
        "action_url" => action_url,
        "body_text" => """
        #{dgettext("notifications", "new_message.body", name: user.display_name, sender: sender_name, app: Brand.name())}

        #{action_url}
        """,
        "body_html" => """
        <p>#{dgettext("notifications", "new_message.body", name: name_html, sender: sender_name_html, app: Brand.name()) |> String.replace("\n", "<br />")}</p>

        <p>
          <a href="#{action_url}" class="btn" style="display: inline-block; padding: 12px 16px; font-size: 18px">
            <img src="#{sender_thumbnail}" style="margin-right: 10px; width: 38px; height: 38px; border-radius: 50%; vertical-align: middle" />
            <span style="vertical-align: middle">#{dgettext("notifications", "new_message.action")}</span>
          </a>
        </p>
        """
      }
      |> Flirtual.ObanWorkers.Email.new()
      |> Oban.insert()
    end)
  end

  def deliver(%User{} = user, :like_digest, options) do
    language = locale(user)

    Gettext.with_locale(language, fn ->
      likes = Keyword.fetch!(options, :likes)
      like_count = length(likes)

      is_premium? = load(user, [:premium]).premium

      action_url =
        if(is_premium?,
          do:
            Application.fetch_env!(:flirtual, :frontend_origin)
            |> URI.merge("/likes")
            |> URI.to_string(),
          else:
            Application.fetch_env!(:flirtual, :frontend_origin)
            |> URI.merge("/browse")
            |> URI.to_string()
        )

      subscription_url =
        Application.fetch_env!(:flirtual, :frontend_origin)
        |> URI.merge("/subscription")
        |> URI.to_string()

      thumbnails =
        likes
        |> Enum.take(3)
        |> Enum.reverse()
        |> Enum.map(fn user_id ->
          variant = if is_premium?, do: "icon", else: "blur"

          Accounts.get_user!(user_id,
            load: [avatar_url: %{variant: variant}],
            authorize?: false
          ).avatar_url
        end)

      %{
        "user_id" => user.id,
        "type" => "marketing",
        "kind" => "like_digest",
        "subject" =>
          dngettext("notifications", "someone_liked_you", "x_people_liked_you", like_count, %{
            count: like_count
          }),
        "action_url" => action_url,
        "body_text" => """
        #{liked_you_this_week(like_count)}

        #{if(is_premium?,
        do: dgettext("notifications", "see_who_likes_you"),
        else: dgettext("notifications", "browse_profiles_to_see_if_its_a_match"))}
        #{action_url}

        #{if(is_premium?, do: "", else: dgettext("notifications", "or_upgrade_to_premium", subscription_url: subscription_url))}
        """,
        "body_html" => """
        <p>#{liked_you_this_week(like_count)}</p>

        <p>#{if(is_premium?,
        do: "<a href=\"#{action_url}\">#{dgettext("notifications", "see_who_likes_you")}</a>",
        else: dgettext("notifications", "browse_profiles_to_see_if_its_a_match_html",
        action_url: action_url,
        subscription_url: subscription_url))}
        </p>

        #{Enum.map_join(thumbnails, "", &"<img src=\"#{&1}\" style=\"width: 50px; height: 50px; border-radius: 50%; margin: 0 5px;\" />")}

        <script type="application/ld+json">
        {
          "@context": "http://schema.org",
          "@type": "EmailMessage",
          "description": "#{if(is_premium?,
        do: dgettext("notifications", "see_who_likes_you"),
        else: dgettext("notifications", "browse_profiles"))}",
          "potentialAction": {
            "@type": "ViewAction",
            "url": "#{action_url}",
            "name": "#{dgettext("notifications", "continue")}"
          },
          "publisher": {
            "@type": "Organization",
            "name": "#{Brand.name()}",
            "url": "#{URI.to_string(Application.fetch_env!(:flirtual, :frontend_origin))}"
          }
        }
        </script>
        """
      }
      |> Flirtual.ObanWorkers.Email.new(priority: 2, unique: [period: 60 * 60 * 24 * 6])
      |> Oban.insert()
    end)
  end

  def deliver(%User{} = user, :deletion_reminder, days: days) do
    language = locale(user)

    {:ok, token} =
      User
      |> AshAuthentication.Info.strategy!(:magic_link)
      |> AshAuthentication.Strategy.MagicLink.request_token_for(user)

    Gettext.with_locale(language, fn ->
      action_url =
        Application.fetch_env!(:flirtual, :frontend_origin)
        |> URI.merge("/login")
        |> URI.append_query("token=#{token}")
        |> URI.to_string()

      {subject, body_text, body_html} = get_reminder(days, action_url)

      %{
        "user_id" => user.id,
        "type" => "transactional",
        "kind" => "deletion_reminder",
        "subject" => subject,
        "action_url" => action_url,
        "body_text" => body_text,
        "body_html" => body_html
      }
      |> Flirtual.ObanWorkers.Email.new()
      |> Oban.insert()
    end)
  end

  def deliver(%User{} = user, :password_changed) do
    language = locale(user)

    action_url =
      Application.fetch_env!(:flirtual, :frontend_origin)
      |> URI.merge("/forgot")
      |> URI.to_string()

    Gettext.with_locale(language, fn ->
      %{
        "user_id" => user.id,
        "reply_to" => "security",
        "language" => language,
        "type" => "transactional",
        "kind" => "password_changed",
        "action_url" => action_url,
        "subject" => dgettext("notifications", "password_changed.subject"),
        "body_text" =>
          dgettext("notifications", "password_changed.body_text", action_url: action_url),
        "body_html" =>
          dgettext("notifications", "password_changed.body_html", action_url: action_url)
      }
      |> Flirtual.ObanWorkers.Email.new()
      |> Oban.insert()
    end)
  end

  def deliver(%User{previous_email: nil}, :email_changed), do: {:ok, nil}

  def deliver(%User{} = user, :email_changed) do
    language = locale(user)

    Gettext.with_locale(language, fn ->
      %{
        "to" => user.previous_email,
        "reply_to" => "security",
        "language" => language,
        "type" => "transactional",
        "kind" => "email_changed",
        "subject" => dgettext("notifications", "email_changed.subject"),
        "body_text" => dgettext("notifications", "email_changed.body_text", email: user.email),
        "body_html" => dgettext("notifications", "email_changed.body_html", email: user.email)
      }
      |> Flirtual.ObanWorkers.Email.new()
      |> Oban.insert()
    end)
  end

  defp liked_you_this_week(count) do
    if Features.homie_mode?(),
      do:
        dngettext(
          "notifications",
          "this_week_1_person_liked_you",
          "this_week_x_people_liked_you",
          count,
          %{count: count}
        ),
      else:
        dngettext(
          "notifications",
          "this_week_1_person_liked_your_profile",
          "this_week_x_people_liked_your_profile",
          count,
          %{count: count}
        )
  end

  defp get_reminder(670, action_url) do
    if Features.homie_mode?() do
      {
        dgettext("notifications", "deletion_reminder_670.subject"),
        dgettext("notifications", "deletion_reminder_670.body_text", action_url: action_url),
        dgettext("notifications", "deletion_reminder_670.body_html", action_url: action_url)
      }
    else
      {
        dgettext("notifications", "deletion_reminder_670.subject"),
        dgettext("notifications", "deletion_reminder_670.body_text_without_homie_mode",
          action_url: action_url
        ),
        dgettext("notifications", "deletion_reminder_670.body_html_without_homie_mode",
          action_url: action_url
        )
      }
    end
  end

  defp get_reminder(700, action_url) do
    {
      dgettext("notifications", "deletion_reminder_700.subject"),
      dgettext("notifications", "deletion_reminder_700.body_text", action_url: action_url),
      dgettext("notifications", "deletion_reminder_700.body_html", action_url: action_url)
    }
  end

  defp get_reminder(723, action_url) do
    if Features.homie_mode?() do
      {
        dgettext("notifications", "deletion_reminder_723.subject"),
        dgettext("notifications", "deletion_reminder_723.body_text", action_url: action_url),
        dgettext("notifications", "deletion_reminder_723.body_html", action_url: action_url)
      }
    else
      {
        dgettext("notifications", "deletion_reminder_723.subject"),
        dgettext("notifications", "deletion_reminder_723.body_text_without_homie_mode",
          action_url: action_url
        ),
        dgettext("notifications", "deletion_reminder_723.body_html_without_homie_mode",
          action_url: action_url
        )
      }
    end
  end
end
