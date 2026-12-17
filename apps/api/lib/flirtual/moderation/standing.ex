defmodule Flirtual.Moderation.Standing do
  @moduledoc """
  A user's standing with moderation: whether they are banned or shadowbanned, the warning they
  must acknowledge, the moderators' note and the user's tags.

  `moderation_status` is the lifecycle: `active`, `shadowbanned` (hidden from everyone else, by
  any of the three shadowbans) or `banned`. A ban outranks shadowbans, and lifting it lifts them
  too. The timestamps say which kinds of shadowban hold, and since when; a check constraint keeps
  the status in step with them, and `Flirtual.Moderation.Changes.RecomputeModerationStatus` moves it.
  """
  use Ash.Resource,
    domain: Flirtual.Moderation,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource, AshStateMachine]

  require Ash.Expr

  alias Flirtual.LegacyShortUUID
  alias Flirtual.Checks
  alias Flirtual.Data.{BanReason, WarnReason}
  alias Flirtual.Moderation.Changes
  alias Flirtual.Moderation.Signals

  rest do
    load [:warned]
  end

  postgres do
    table "users"
    repo Flirtual.Repo

    migration_types moderation_status: :text,
                    tags: {:array, :citext}

    migration_defaults moderation_status: ~S("active"),
                       tags: "[]"

    check_constraints do
      check_constraint :moderation_status, "moderation_status_matches_bans",
        check: """
        (moderation_status = 'banned') = (banned_at IS NOT NULL)
        AND (moderation_status = 'shadowbanned') = (
          banned_at IS NULL
          AND coalesce(auto_shadowbanned_at, indef_shadowbanned_at, warn_shadowbanned_at) IS NOT NULL
        )
        """
    end
  end

  field_policies do
    field_policy [:tags, :moderator_message, :warned] do
      authorize_if always()
    end

    field_policy [
      :moderation_status,
      :moderator_note,
      :banned_at,
      :auto_shadowbanned_at,
      :indef_shadowbanned_at,
      :warn_shadowbanned_at,
      :payments_banned_at
    ] do
      description "moderators"
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end

    field_policy :retained_until do
      description "admins"
      authorize_if {Checks.ActorHasTag, tag: :admin}
    end
  end

  state_machine do
    state_attribute(:moderation_status)
    initial_states([:active])
    default_initial_state(:active)

    transitions do
      transition(:ban, from: [:active, :shadowbanned], to: :banned)
      transition(:ban_underage, from: [:active, :shadowbanned], to: :banned)
      transition(:unban, from: :banned, to: :active)
      transition(:unban_age_verified, from: :banned, to: :active)
      transition(:shadowban, from: [:active, :shadowbanned], to: :shadowbanned)
      transition(:unshadowban, from: [:shadowbanned, :banned], to: [:active, :banned])
      transition(:auto_shadowban, from: :*, to: [:shadowbanned, :banned])
      transition(:lift_auto_shadowban, from: :*, to: :*)
      transition(:warn, from: :*, to: :*)
      transition(:revoke_warning, from: :*, to: :*)
      transition(:acknowledge_warning, from: :*, to: :*)
    end
  end

  actions do
    defaults [:read]

    action :unban_age_verified_user do
      description "Lift an underage ban once its user passes an age check made after it."
      argument :signal, Signals.AgeVerificationPassed, allow_nil?: false

      run fn input, _context ->
        signal = input.arguments.signal

        case Ash.get(__MODULE__, signal.user_id, authorize?: false) do
          {:ok, %{moderation_status: :banned} = standing} ->
            standing
            |> Ash.Changeset.for_update(
              :unban_age_verified,
              %{age_verification_id: signal.age_verification_id},
              authorize?: false
            )
            |> Ash.update()
            |> case do
              {:ok, _} -> :ok
              {:error, %Ash.Error.Invalid{}} -> :ok
              error -> error
            end

          _ ->
            :ok
        end
      end
    end

    action :search, :map do
      description "A page of the users matching a moderator's search, as their ids."

      constraints fields: [
                    ids: [type: {:array, LegacyShortUUID}, allow_nil?: false],
                    has_more: [type: :boolean, allow_nil?: false]
                  ]

      argument :search, :string, default: "", constraints: [allow_empty?: true, trim?: false]

      argument :status, :atom,
        constraints: [one_of: [:visible, :finished_profile, :onboarded, :registered]]

      argument :tags, {:array, :string}, default: []

      argument :sort, :atom,
        default: :created_at,
        constraints: [
          one_of: [
            :similarity,
            :created_at,
            :updated_at,
            :active_at,
            :born_at,
            :banned_at,
            :auto_shadowbanned_at,
            :indef_shadowbanned_at,
            :warn_shadowbanned_at,
            :payments_banned_at,
            :email_confirmed_at,
            :deactivated_at
          ]
        ]

      argument :order, :atom, default: :desc, constraints: [one_of: [:asc, :desc]]
      argument :limit, :integer, default: 10, constraints: [min: 1, max: 100]
      argument :offset, :integer, default: 0, constraints: [min: 0]

      run fn input, _context -> Flirtual.Moderation.UserSearch.search(input.arguments) end
    end

    update :ban do
      description """
      Ban a user: they are signed out of everything but their ban. With `retained_until`, an
      admin also keeps their account until then, as `retain` does.
      """

      require_atomic? false

      argument :reason_id, :string, allow_nil?: false
      argument :message, :string, constraints: [min_length: 8, max_length: 10_000]
      argument :retained_until, :utc_datetime

      validate {Flirtual.Moderation.Validations.Entry, argument: :reason_id, of: BanReason}
      validate compare(:retained_until, greater_than: &DateTime.utc_now/0)

      change {Changes.Retain, until: :retained_until}

      change set_attribute(:banned_at, &Flirtual.Moderation.Standing.now/0)
      change set_attribute(:auto_shadowbanned_at, nil)
      change Changes.RecomputeModerationStatus
      change Changes.ReviewReportsSilently
      emit Signals, :standing_changed, dynamic?: true

      change {Changes.Record, type: :banned, event: &__MODULE__.ban_event/1, reviews: :ban}
      change Changes.Deliver
    end

    update :ban_underage do
      description "Ban a user found to be under 18, until they verify their age."
      require_atomic? false

      argument :source, :map, allow_nil?: false

      change set_attribute(:banned_at, &Flirtual.Moderation.Standing.now/0)
      change set_attribute(:auto_shadowbanned_at, nil)
      change Changes.RecomputeModerationStatus
      change Changes.ReviewReportsSilently
      emit Signals, :standing_changed, dynamic?: true

      change {Changes.Record,
              type: :banned, event: &__MODULE__.underage_ban_event/1, reviews: :ban}
    end

    update :unban do
      require_atomic? false

      change set_attribute(:banned_at, nil)
      change set_attribute(:auto_shadowbanned_at, nil)
      change set_attribute(:indef_shadowbanned_at, nil)
      change set_attribute(:warn_shadowbanned_at, nil)
      change Changes.RecomputeModerationStatus
      emit Signals, :standing_changed, dynamic?: true
      change {Changes.Record, type: :unbanned, revokes: [:banned, :indef_shadowbanned]}
    end

    update :unban_age_verified do
      description "Lift an underage ban once the user passed an age check made after it."
      require_atomic? false

      argument :age_verification_id, LegacyShortUUID, allow_nil?: false

      change Changes.VerifiedAfterBan
      change set_attribute(:born_at, nil)

      change set_attribute(:banned_at, nil)
      change set_attribute(:auto_shadowbanned_at, nil)
      change set_attribute(:indef_shadowbanned_at, nil)
      change set_attribute(:warn_shadowbanned_at, nil)
      change Changes.RecomputeModerationStatus
      emit Signals, :standing_changed, dynamic?: true

      change {Changes.Record,
              type: :unbanned,
              event: &__MODULE__.age_verified_unban_event/1,
              revokes: [:banned, :indef_shadowbanned]}
    end

    update :shadowban do
      description "Hide a user from everyone else until a moderator lifts it."
      require_atomic? false

      change set_attribute(:indef_shadowbanned_at, &Flirtual.Moderation.Standing.now/0)
      change Changes.RecomputeModerationStatus
      emit Signals, :standing_changed, dynamic?: true
      change {Changes.Record, type: :indef_shadowbanned}
    end

    update :unshadowban do
      description "Lift every shadowban: a moderator's, a warning's and the reports'."
      require_atomic? false

      change set_attribute(:auto_shadowbanned_at, nil)
      change set_attribute(:indef_shadowbanned_at, nil)
      change set_attribute(:warn_shadowbanned_at, nil)
      change Changes.RecomputeModerationStatus
      emit Signals, :standing_changed, dynamic?: true
      change {Changes.Record, type: :unindef_shadowbanned, revokes: [:indef_shadowbanned]}
    end

    update :auto_shadowban do
      description "Hide a user reported by several people until their reports are reviewed."
      require_atomic? false

      change set_attribute(:auto_shadowbanned_at, &Flirtual.Moderation.Standing.now/0)
      change Changes.RecomputeModerationStatus
    end

    update :lift_auto_shadowban do
      require_atomic? false

      change set_attribute(:auto_shadowbanned_at, nil)
      change Changes.RecomputeModerationStatus
    end

    update :warn do
      description "Show the user a message they must acknowledge, optionally hiding them until then."
      require_atomic? false

      argument :reason_id, :string, allow_nil?: false

      argument :message, :string,
        allow_nil?: false,
        constraints: [min_length: 8, max_length: 10_000]

      argument :shadowban, :boolean, default: false

      validate {Flirtual.Moderation.Validations.Entry, argument: :reason_id, of: WarnReason}

      change set_attribute(:moderator_message, arg(:message))
      change Changes.WarnShadowban
      change Changes.RecomputeModerationStatus
      emit Signals, :standing_changed, dynamic?: true

      change {Changes.Record, type: :warned, event: &__MODULE__.warn_event/1, reviews: :warn}
      change Changes.Deliver
    end

    update :revoke_warning do
      require_atomic? false

      change set_attribute(:moderator_message, nil)
      change set_attribute(:warn_shadowbanned_at, nil)
      change Changes.RecomputeModerationStatus
      emit Signals, :standing_changed, dynamic?: true
      change {Changes.Record, type: :warn_revoked, revokes: [:warned]}
    end

    update :acknowledge_warning do
      require_atomic? false

      validate present(:moderator_message), message: "there is no warning to acknowledge"

      change {Changes.Record,
              type: :warn_acknowledged,
              event: &__MODULE__.acknowledgement_event/1,
              acknowledges: [:warned]}

      change set_attribute(:moderator_message, nil)
      change set_attribute(:warn_shadowbanned_at, nil)
      change Changes.RecomputeModerationStatus
      emit Signals, :standing_changed, dynamic?: true
    end

    update :ban_payments do
      require_atomic? false
      change set_attribute(:payments_banned_at, &Flirtual.Moderation.Standing.now/0)
      change {Changes.Record, type: :payments_banned}
    end

    update :unban_payments do
      require_atomic? false
      change set_attribute(:payments_banned_at, nil)
      change {Changes.Record, type: :payments_unbanned, revokes: [:payments_banned]}
    end

    update :retain do
      description """
      Keep a user's account until a date, past their deleting it and past pruning, which would
      otherwise erase it; retaining again moves the date.
      """

      require_atomic? false

      argument :until, :utc_datetime, allow_nil?: false
      validate compare(:until, greater_than: &DateTime.utc_now/0)
      change {Changes.Retain, until: :until}
    end

    update :release_retention do
      description "Stop keeping a user's account; pruning erases it once it would have."
      require_atomic? false
      change Changes.Retain
    end

    update :update_note do
      description "Replace the moderators' note on a user; null clears it."
      accept [:moderator_note]
    end

    update :add_tag do
      argument :tag, :atom,
        allow_nil?: false,
        constraints: [one_of: Flirtual.Accounts.User.tags()]

      change atomic_update(
               :tags,
               expr(
                 fragment(
                   "case when ? = any(?) then ? else array_append(?, ?) end",
                   type(^arg(:tag), :string),
                   tags,
                   tags,
                   tags,
                   type(^arg(:tag), :string)
                 )
               ),
               cast_atomic?: false
             )
    end

    update :remove_tag do
      argument :tag, :atom,
        allow_nil?: false,
        constraints: [one_of: Flirtual.Accounts.User.tags()]

      change atomic_update(
               :tags,
               expr(fragment("array_remove(?, ?)", tags, type(^arg(:tag), :string))),
               cast_atomic?: false
             )
    end
  end

  policies do
    policy action_type(:read) do
      description "the user themself, moderators and admins"
      authorize_if expr(id == ^actor(:id))
      authorize_if {Checks.ActorHasTag, tag: :moderator}
      authorize_if {Checks.ActorHasTag, tag: :admin}
    end

    policy action(:search) do
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end

    policy action(:ban) do
      description "moderators, never on themselves or on a review account"
      forbid_if expr(id == ^actor(:id))
      forbid_if expr(not is_nil(tags) and :review in tags)
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end

    policy [action(:ban), changing_attributes([:retained_until])] do
      description "admins, to retain the account they ban"
      authorize_if {Checks.ActorHasTag, tag: :admin}
    end

    policy action(:warn) do
      description "moderators, never on themselves"
      forbid_unless expr(id != ^actor(:id))
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end

    policy action([:shadowban, :unshadowban, :revoke_warning, :update_note]) do
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end

    policy action([
             :unban,
             :ban_payments,
             :unban_payments,
             :retain,
             :release_retention,
             :add_tag,
             :remove_tag
           ]) do
      authorize_if {Checks.ActorHasTag, tag: :admin}
    end

    policy action(:acknowledge_warning) do
      authorize_if expr(id == ^actor(:id))
    end

    policy action(:ban_underage) do
      description "the user, when what they tell the app puts them under 18"
      authorize_if expr(id == ^actor(:id))
    end

    policy action(:unban_age_verified_user) do
      authorize_if Ash.Policy.Check.Builtins.signal_in(Signals, :age_verification_passed)
    end

    policy action([:unban_age_verified, :auto_shadowban, :lift_auto_shadowban]) do
      description "only moderation itself, from a report or an age check"
      forbid_if always()
    end
  end

  attributes do
    attribute :id, LegacyShortUUID, primary_key?: true, allow_nil?: false, public?: true

    attribute :moderation_status, :atom,
      constraints: [one_of: [:active, :shadowbanned, :banned]],
      allow_nil?: false,
      default: :active,
      public?: true

    attribute :tags, {:array, :atom}, allow_nil?: false, default: [], public?: true
    attribute :moderator_message, :string, public?: true
    attribute :moderator_note, :string, public?: true, constraints: [max_length: 10_000]
    attribute :born_at, :date

    for field <- [
          :banned_at,
          :auto_shadowbanned_at,
          :indef_shadowbanned_at,
          :warn_shadowbanned_at,
          :payments_banned_at,
          :retained_until
        ] do
      attribute field, :utc_datetime, public?: true
    end
  end

  signals_in do
    from Signals do
      on :age_verification_passed, :unban_age_verified_user
    end
  end

  calculations do
    calculate :warned, :boolean, expr(not is_nil(moderator_message)), public?: true
  end

  @doc false
  def now, do: DateTime.utc_now() |> DateTime.truncate(:second)

  @doc false
  def ban_event(changeset),
    do: %{
      reason_id: Ash.Changeset.get_argument(changeset, :reason_id),
      message: Ash.Changeset.get_argument(changeset, :message)
    }

  @doc false
  def underage_ban_event(changeset),
    do: %{
      reason_id: "underage",
      automatic: true,
      details: Ash.Changeset.get_argument(changeset, :source)
    }

  @doc false
  def age_verified_unban_event(changeset) do
    id = Ash.Changeset.get_argument(changeset, :age_verification_id)
    method = changeset.context[:age_verification_method]

    %{
      automatic: true,
      details: %{source: "age_verification", age_verification_id: id, method: method}
    }
  end

  @doc false
  def warn_event(changeset),
    do: %{
      reason_id: Ash.Changeset.get_argument(changeset, :reason_id),
      message: Ash.Changeset.get_argument(changeset, :message),
      details: %{shadowbanned: Ash.Changeset.get_argument(changeset, :shadowban)}
    }

  @doc false
  def acknowledgement_event(changeset),
    do: %{message: Ash.Changeset.get_data(changeset, :moderator_message)}
end
