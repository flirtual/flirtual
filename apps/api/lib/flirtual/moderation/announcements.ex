defmodule Flirtual.Moderation.Announcements do
  @moduledoc """
  What moderation tells others once an action commits, each in a job of its own: Discord's
  moderation channels, the banned user's email, the services that show a user (search,
  Listmonk, TalkJS, the queue), and Freshdesk for an appeal.
  """
  use Ash.Resource,
    domain: Flirtual.Moderation,
    authorizers: [Ash.Policy.Authorizer]

  alias Flirtual.{Discord, Freshdesk, ObanWorkers, Repo, User}
  alias Flirtual.Data.{BanReason, WarnReason}
  alias Flirtual.Moderation.{Appeal, Event, Report, Signals}

  @delivery {AshOban.Signals, queue: :default}

  actions do
    action :announce_standing do
      argument :signal, Signals.StandingChanged, allow_nil?: false
      run fn input, _context -> announce_standing(input.arguments.signal) end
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
    policy action(:announce_standing) do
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
      on :report_filed, :announce_report, delivery: @delivery
      on :report_reviewed, :announce_review, delivery: @delivery
      on :appeal_filed, :file_appeal_ticket, delivery: @delivery
    end
  end

  @visible [:user_changed, :listmonk, :compute_queue, :talkjs]

  defp announce_standing(%{user_id: user_id, event_id: event_id}) do
    event = Ash.get!(Event, event_id, authorize?: false)
    user = user(user_id)
    moderator = (event.moderator_id && user(event.moderator_id)) || user

    case event.type do
      :banned ->
        reason = BanReason.get(event.reason_id)

        with {:ok, _} <- ObanWorkers.update_user(user.id, [:user_changed, :listmonk, :talkjs]),
             {:ok, _} <- User.Email.deliver(user, :suspended, reason, event.message) do
          Discord.deliver_webhook(:suspended,
            user: user,
            moderator: moderator,
            reason: reason,
            message: event.message || User.Email.ban_reason_details(reason, nil),
            automatic: if(event.automatic, do: event.details)
          )
        end

      :unbanned ->
        with {:ok, _} <- ObanWorkers.update_user(user.id, @visible) do
          Discord.deliver_webhook(:unsuspended,
            user: user,
            moderator: moderator,
            automatic: if(event.automatic, do: event.details)
          )
        end

      type when type in [:indef_shadowbanned, :unindef_shadowbanned] ->
        with {:ok, _} <- ObanWorkers.update_user(user.id, @visible),
             do: Discord.deliver_webhook(type, user: user, moderator: moderator)

      :warned ->
        with {:ok, _} <- ObanWorkers.update_user(user.id, [:user_changed, :talkjs]) do
          Discord.deliver_webhook(:warned,
            user: user,
            moderator: moderator,
            reason: WarnReason.get(event.reason_id),
            message: event.message,
            shadowbanned: event.details["shadowbanned"] == true,
            at: event.created_at
          )
        end

      :warn_revoked ->
        with {:ok, _} <- ObanWorkers.update_user(user.id, [:user_changed, :talkjs]),
             do:
               Discord.deliver_webhook(:warn_revoked,
                 user: user,
                 moderator: moderator,
                 at: event.created_at
               )

      :warn_acknowledged ->
        with {:ok, _} <- ObanWorkers.update_user(user.id, [:user_changed, :talkjs]),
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
    with {:ok, _} <- ObanWorkers.update_user(report.target_id, [:user_changed, :talkjs]) do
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
    with {:ok, _} <-
           if(lifted?,
             do: ObanWorkers.update_user(report.target_id, [:user_changed, :talkjs]),
             else: {:ok, nil}
           ) do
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
      user = user(appeal.user_id)
      ban = appeal.ban_id && Ash.get!(Event, appeal.ban_id, authorize?: false)
      name = User.display_name(user)
      fields = Freshdesk.config(:appeal_fields)

      Freshdesk.ticket(%{
        subject: "#{Flirtual.Brand.name()} ban appeal - #{name}",
        body: appeal.message,
        name: name,
        email: user.email,
        phone: user.phone_number,
        group_id: Freshdesk.config(:moderation_group_id),
        custom_fields: %{
          fields.profile => User.url(user, :id) |> URI.to_string(),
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
    do: User.display_name(user(id))

  defp moderator_name(%Event{automatic: true}), do: "Automatic"
  defp moderator_name(_), do: nil

  defp reason_name(id) do
    case BanReason.get(id) do
      %BanReason{name: name} -> name
      _ -> nil
    end
  end

  defp user(id), do: User |> Repo.get!(id) |> Repo.preload(User.default_assoc())
end
