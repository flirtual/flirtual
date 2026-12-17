defmodule Flirtual.Moderation.Announcements do
  @moduledoc """
  What moderation tells others once an action commits, each in a job of its own: Discord's
  moderation channels, the services that show a user (search, Listmonk, TalkJS, the queue), and
  Freshdesk for an appeal. A moderator's ban's Discord post and email, and a warning's post, go
  out before the action commits instead (`deliver/1`, from `Changes.Deliver`): if one fails, so
  does it, and a ban's post is deleted again when its email fails. An automatic (underage) ban
  always commits; its post and email each go out in a job of their own, retried until delivered.
  """
  use Ash.Resource,
    domain: Flirtual.Moderation,
    authorizers: [Ash.Policy.Authorizer]

  require Logger

  alias Flirtual.{Accounts, Discord, Freshdesk, ObanWorkers, Profiles}
  alias Flirtual.Accounts.{Email, User}
  alias Flirtual.Data.{BanReason, WarnReason}
  alias Flirtual.Errors.Failed
  alias Flirtual.Moderation.{Appeal, Event, Report, Signals}

  @delivery {AshOban.Signals, queue: :default}

  actions do
    action :announce_standing do
      argument :signal, Signals.StandingChanged, allow_nil?: false
      run fn input, _context -> announce_standing(input.arguments.signal) end
    end

    action :post_automatic_ban do
      description "Posts an automatic ban to Discord, retried until it's delivered."
      argument :signal, Signals.StandingChanged, allow_nil?: false

      run fn input, _context ->
        automatic_ban(input.arguments.signal, fn event ->
          with {:ok, _} <- post(event), do: :ok
        end)
      end
    end

    action :email_automatic_ban do
      description "Emails the user an automatic ban, retried until it's delivered."
      argument :signal, Signals.StandingChanged, allow_nil?: false
      run fn input, _context -> automatic_ban(input.arguments.signal, &email/1) end
    end

    action :announce_report do
      argument :signal, Signals.ReportFiled, allow_nil?: false
      run fn input, _context -> announce_report(input.arguments.signal) end
    end

    action :announce_review do
      argument :signal, Signals.ReportReviewed, allow_nil?: false
      run fn input, context -> announce_review(input.arguments.signal, context.actor) end
    end

    action :file_appeal_ticket do
      argument :signal, Signals.AppealFiled, allow_nil?: false
      run fn input, _context -> file_appeal_ticket(input.arguments.signal) end
    end
  end

  policies do
    policy action([:announce_standing, :post_automatic_ban, :email_automatic_ban]) do
      authorize_if Ash.Policy.Check.Builtins.signal_in(Signals, :standing_changed)
    end

    policy action(:announce_report) do
      authorize_if Ash.Policy.Check.Builtins.signal_in(Signals, :report_filed)
    end

    policy action(:announce_review) do
      authorize_if Ash.Policy.Check.Builtins.signal_in(Signals, :report_reviewed)
    end

    policy action(:file_appeal_ticket) do
      authorize_if Ash.Policy.Check.Builtins.signal_in(Signals, :appeal_filed)
    end
  end

  signals_in do
    from Signals do
      on :standing_changed, :announce_standing, delivery: @delivery
      on :standing_changed, :post_automatic_ban, delivery: @delivery
      on :standing_changed, :email_automatic_ban, delivery: @delivery
      on :report_filed, :announce_report, delivery: @delivery
      on :report_reviewed, :announce_review, delivery: @delivery
      on :appeal_filed, :file_appeal_ticket, delivery: @delivery
    end
  end

  def deliver(%Event{type: :banned} = event) do
    with {:ok, post} <- post(event) do
      case email(event) do
        :ok ->
          :ok

        error ->
          Discord.delete_webhook_message(post)
          error
      end
    end
  end

  def deliver(%Event{type: :warned} = event) do
    with {:ok, _} <- post(event), do: :ok
  end

  defp post(%Event{type: :banned} = event) do
    {user, moderator} = people(event)
    reason = BanReason.get(event.reason_id)

    posted(
      Discord.deliver_webhook(:suspended,
        user: user,
        moderator: moderator,
        reason: reason,
        message: event.message || Email.ban_reason_details(reason, nil),
        automatic: if(event.automatic, do: event.details)
      )
    )
  end

  defp post(%Event{type: :warned} = event) do
    {user, moderator} = people(event)

    posted(
      Discord.deliver_webhook(:warned,
        user: user,
        moderator: moderator,
        reason: WarnReason.get(event.reason_id),
        message: event.message,
        shadowbanned: event.details["shadowbanned"] == true,
        at: event.created_at
      )
    )
  end

  defp email(%Event{type: :banned} = event) do
    user = user(event.user_id)
    emailed(Email.deliver(user, :suspended, BanReason.get(event.reason_id), event.message))
  end

  defp automatic_ban(%{event_id: event_id}, deliver) do
    case Ash.get!(Event, event_id, authorize?: false) do
      %Event{type: :banned, automatic: true} = event -> deliver.(event)
      _ -> :ok
    end
  end

  defp people(event) do
    user = user(event.user_id)
    {user, (event.moderator_id && user(event.moderator_id)) || user}
  end

  defp posted({:ok, _} = posted), do: posted

  defp posted({:error, reason}) do
    Logger.error("Moderation post failed: #{inspect(reason)}")
    {:error, Failed.exception(status: 502, code: :moderation_post_failed)}
  end

  defp emailed({:ok, _}), do: :ok

  defp emailed({:error, reason}) do
    Logger.error("Ban email failed: #{inspect(reason)}")
    {:error, Failed.exception(status: 502, code: :ban_email_failed)}
  end

  defp announce_standing(%{event_id: event_id}) do
    event = Ash.get!(Event, event_id, authorize?: false)
    {user, moderator} = people(event)

    case event.type do
      type when type in [:banned, :warned] ->
        changed(user.id)

      :unbanned ->
        with :ok <- changed(user.id, matching: true) do
          Discord.deliver_webhook(:unsuspended,
            user: user,
            moderator: moderator,
            automatic: if(event.automatic, do: event.details)
          )
        end

      type when type in [:indef_shadowbanned, :unindef_shadowbanned] ->
        with :ok <- changed(user.id, matching: true),
             do: Discord.deliver_webhook(type, user: user, moderator: moderator)

      :warn_revoked ->
        with :ok <- changed(user.id),
             do:
               Discord.deliver_webhook(:warn_revoked,
                 user: user,
                 moderator: moderator,
                 at: event.created_at
               )

      :warn_acknowledged ->
        with :ok <- changed(user.id),
             do:
               Discord.deliver_webhook(:warn_acknowledged,
                 user: user,
                 at: event.created_at,
                 message: event.message
               )

      _ ->
        :ok
    end
  end

  defp announce_report(%{report_id: report_id}) do
    case Ash.get!(Report, report_id, authorize?: false) do
      %Report{user_id: user_id, target_id: target_id} = report
      when is_binary(user_id) and is_binary(target_id) ->
        deliver_report(report)

      _ ->
        :ok
    end
  end

  defp deliver_report(report) do
    with :ok <- changed(report.target_id) do
      Discord.deliver_webhook(
        :report,
        report
        |> Map.from_struct()
        |> Map.merge(%{user: user(report.user_id), target: user(report.target_id)})
      )
    end
  end

  defp announce_review(%{report_id: report_id, lifted_shadowban: lifted?}, actor) do
    case Ash.get!(Report, report_id, authorize?: false) do
      %Report{target_id: target_id} = report when is_binary(target_id) ->
        deliver_review(report, lifted?, actor)

      _ ->
        :ok
    end
  end

  defp deliver_review(report, lifted?, actor) do
    with :ok <- if(lifted?, do: changed(report.target_id), else: :ok) do
      Discord.deliver_webhook(:review_report,
        report: report |> Map.from_struct() |> Map.put(:target, user(report.target_id)),
        moderator: user(actor.id),
        was_shadow_banned: lifted?
      )
    end
  end

  defp file_appeal_ticket(%{appeal_id: appeal_id}) do
    if Freshdesk.configured?() do
      appeal = Ash.get!(Appeal, appeal_id, authorize?: false)
      user = Accounts.get_user!(appeal.user_id, load: [:display_name], authorize?: false)
      ban = appeal.ban_id && Ash.get!(Event, appeal.ban_id, authorize?: false)
      name = user.display_name
      fields = Freshdesk.config(:appeal_fields)

      Freshdesk.ticket(%{
        subject: "#{Flirtual.Brand.name()} ban appeal - #{name}",
        body: appeal.message,
        name: name,
        email: user.email,
        phone: user.phone_number,
        group_id: Freshdesk.config(:moderation_group_id),
        custom_fields: %{
          fields.profile => User.url(user),
          fields.date => ban && ban.created_at |> DateTime.to_date() |> Date.to_iso8601(),
          fields.moderator => moderator_name(ban),
          fields.reason => ban && ban.reason_id && reason_name(ban.reason_id),
          fields.details => ban && ban.message
        }
      })
      |> then(&%{"ticket" => &1})
      |> ObanWorkers.Freshdesk.new()
      |> Oban.insert()
      |> case do
        {:ok, _} -> :ok
        error -> error
      end
    else
      :ok
    end
  end

  defp moderator_name(%Event{moderator_id: id}) when is_binary(id),
    do: Accounts.get_user!(id, load: [:display_name], authorize?: false).display_name

  defp moderator_name(%Event{automatic: true}), do: "Automatic"
  defp moderator_name(_), do: nil

  defp reason_name(id) do
    case BanReason.get(id) do
      %BanReason{name: name} -> name
      _ -> nil
    end
  end

  defp user(id), do: Accounts.get_user!(id, authorize?: false)

  # Showing someone again also changes who their own queues may hold.
  defp changed(user_id, opts \\ []) do
    with :ok <- Accounts.user_changed(user_id, authorize?: false) do
      if opts[:matching],
        do: Profiles.matching_changed(user_id, authorize?: false),
        else: :ok
    end
  end
end
