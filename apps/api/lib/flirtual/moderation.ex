defmodule Flirtual.Moderation do
  @moduledoc """
  What moderators do to accounts, and what they review: bans, shadowbans, warnings, notes and
  tags on a user's standing; reports, flags, the moderation event log, appeals and age
  verification. Every action records its moderation event in the same transaction, and what it
  tells the world (Discord, emails, Freshdesk, search) goes out through
  `Flirtual.Moderation.Signals` listeners, in jobs after the transaction commits.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain, Ash.Policy.Authorizer]

  alias Flirtual.Moderation.{
    AgeVerification,
    Announcements,
    Appeal,
    Event,
    Flag,
    Report,
    Standing,
    Translation
  }

  rest do
    routes do
      base_route "/moderation/standings", Standing do
        param :user_id

        get :read, operation_id: "getStanding"
        post :search, route: "/search", operation_id: "searchUsers"
        put :update_note, route: "/:user_id/note", operation_id: "updateNote"
        put :ban, route: "/:user_id/ban", operation_id: "banUser"
        delete :unban, route: "/:user_id/ban", operation_id: "unbanUser"
        put :shadowban, route: "/:user_id/shadowban", operation_id: "shadowbanUser"
        delete :unshadowban, route: "/:user_id/shadowban", operation_id: "unshadowbanUser"
        put :ban_payments, route: "/:user_id/payments-ban", operation_id: "banPayments"
        delete :unban_payments, route: "/:user_id/payments-ban", operation_id: "unbanPayments"
        put :retain, route: "/:user_id/retention", operation_id: "retainUser"
        delete :release_retention, route: "/:user_id/retention", operation_id: "releaseRetention"
        put :warn, route: "/:user_id/warning", operation_id: "warnUser"
        patch :acknowledge_warning, route: "/:user_id/warning", operation_id: "acknowledgeWarning"
        delete :revoke_warning, route: "/:user_id/warning", operation_id: "revokeWarning"
      end

      base_route "/users", Standing do
        param :user_id

        put :add_tag, route: "/:user_id/tags/:tag", operation_id: "addUserTag"
        delete :remove_tag, route: "/:user_id/tags/:tag", operation_id: "removeUserTag"
      end

      base_route "/moderation/events", Event do
        param :event_id

        index :queue, route: "/", operation_id: "listModerationEvents"
        patch :review, operation_id: "reviewModerationEvent"
      end

      # A user's history sits with their standing; the queue above spans everyone.
      base_route "/moderation/standings/:user_id/events", Event do
        index :for_user, route: "/", operation_id: "listUserModerationEvents"
      end

      base_route "/moderation/reports", Report do
        param :report_id

        index :queue, route: "/", operation_id: "listReports"
        post :create, operation_id: "createReport"
        post :review_all_against, route: "/review-all", operation_id: "reviewReportsAgainst"
        get :read, operation_id: "getReport"
        patch :review, operation_id: "reviewReport"
      end

      base_route "/moderation/flags", Flag do
        param :flag_id

        index :search, route: "/", operation_id: "searchFlags"
        post :create, operation_id: "createFlag"
        delete :destroy, operation_id: "deleteFlag"
      end

      base_route "/moderation/appeals", Appeal do
        post :create, operation_id: "createAppeal"
      end

      base_route "/moderation/translations", Translation do
        post :translate, route: "/", operation_id: "translateText"
      end

      base_route "/users/:user_id/age-verification", AgeVerification do
        get :current, route: "/", operation_id: "getAgeVerification"
        post :start, operation_id: "startAgeVerification"
        post :record_age_range, route: "/age-range", operation_id: "recordAgeRange"
      end
    end
  end

  resources do
    resource Standing do
      define :get_standing, action: :read, get_by: [:id]
      define :ban_user, action: :ban, args: [:reason_id]
      define :unban_user, action: :unban
      define :shadowban_user, action: :shadowban
      define :unshadowban_user, action: :unshadowban
      define :warn_user, action: :warn, args: [:reason_id, :message]
      define :revoke_warning, action: :revoke_warning
      define :acknowledge_warning, action: :acknowledge_warning
      define :ban_payments, action: :ban_payments
      define :unban_payments, action: :unban_payments
      define :retain_user, action: :retain, args: [:until]
      define :release_retention, action: :release_retention
      define :update_note, action: :update_note, args: [:moderator_note]
      define :add_tag, action: :add_tag, args: [:tag]
      define :remove_tag, action: :remove_tag, args: [:tag]
      define :ban_underage, action: :ban_underage, args: [:source]
      define :unban_age_verified, action: :unban_age_verified, args: [:age_verification_id]
    end

    resource Event do
      define :record_event,
        action: :record,
        args: [:type],
        default_options: [authorize?: false]

      define :review_event, action: :review

      define :get_active_event,
        action: :active,
        args: [:user_id, :type],
        get?: true,
        not_found_error?: false

      define :list_removed_images,
        action: :removed_images,
        args: [:user_id],
        default_options: [authorize?: false]

      define :flag_repeated,
        action: :repeated,
        args: [:user_id, :type, :identity],
        default_options: [authorize?: false]

      define :review_image_flags_silently,
        action: :review_image_flags_silently,
        args: [:image_id, :reviewer_id],
        default_options: [authorize?: false]

      define :forget_user_events,
        action: :forget_user,
        args: [:user_id],
        default_options: [authorize?: false]
    end

    resource Report do
      define :report_user, action: :create, args: [:target_id, :reason_id]
      define :review_report, action: :review
      define :review_reports_against, action: :review_all_against, args: [:target_id]
    end

    resource Flirtual.Moderation.Hash do
      define :check_hash, action: :check, args: [:user_id, :type, :text]
      define :suspend_hashes, action: :suspend, args: [:user_id, :suspended_url]
      define :forget_hashes, action: :forget, args: [:user_id]
      define :get_hash_suspension, action: :suspension, args: [:user_id], not_found_error?: false
    end

    resource Flag do
      define :create_flag, action: :create, args: [:type, :flag]

      define :get_flag,
        action: :matching,
        args: [:type, :flag],
        not_found_error?: false,
        default_options: [authorize?: false]

      define :flags_in_text,
        action: :in_text,
        args: [:text],
        default_options: [authorize?: false]
    end

    resource Appeal do
      define :appeal_ban, action: :create, args: [:message]
    end

    resource Announcements
    resource Translation
    resource AgeVerification.Receipt

    resource AgeVerification do
      define :start_age_verification, action: :start
      define :get_age_verification, action: :current, not_found_error?: false
      define :refresh_age_verification, action: :refresh
    end
  end

  policies do
    policy always() do
      authorize_if {Flirtual.Checks.ActorNotBanned,
                    allow_banned: [
                      {Appeal, :create},
                      {Appeal, :read},
                      {AgeVerification, :current},
                      {AgeVerification, :start}
                    ]}
    end
  end
end
