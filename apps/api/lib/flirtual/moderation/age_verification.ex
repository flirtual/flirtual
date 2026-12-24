defmodule Flirtual.Moderation.AgeVerification do
  @moduledoc """
  A check that a user is at least 18: a Yoti session a user banned as underage starts to lift
  their ban, or the age range Apple or Google reported for them.

  `status` is the lifecycle. A Yoti check starts `pending` and moves as Yoti reports on it, by
  `refresh`: when the user returns, and when Yoti notifies us
  (`Flirtual.Moderation.AgeVerification.Receipt`). Yoti lets the user try again in the same
  session, so only `complete` is final: a check that errored can still pass. A passed check
  emits `:age_verification_passed`, which lifts an underage ban made before it. A platform's
  report is `complete` from the start.
  """
  use Ash.Resource,
    domain: Flirtual.Moderation,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource, AshStateMachine, AshRateLimiter]

  require Ash.Query

  alias Flirtual.LegacyShortUUID
  alias Flirtual.Checks
  alias Flirtual.Moderation.AgeVerification.{Refresh, Required, Start}
  alias Flirtual.Moderation.Signals

  @threshold 18
  @unfinished [:pending, :in_progress]
  @statuses [:pending, :in_progress, :complete, :fail, :error, :cancelled, :expired, :unknown]

  rest do
    load [:url]
  end

  postgres do
    table "age_verifications"
    repo Flirtual.Repo

    migration_types provider: :text,
                    status: :text,
                    threshold: :integer,
                    age: :integer,
                    age_lower: :integer,
                    age_upper: :integer

    references do
      reference :user, on_delete: :delete
    end

    custom_indexes do
      index [:user_id]
    end
  end

  field_policies do
    field_policy [
      :session_id,
      :evidence_id,
      :age,
      :age_lower,
      :age_upper,
      :declaration,
      :region
    ] do
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end

    field_policy :* do
      authorize_if always()
    end
  end

  state_machine do
    state_attribute(:status)
    initial_states([:pending, :complete])
    default_initial_state(:pending)

    transitions do
      transition(:refresh, from: @statuses -- [:complete], to: @statuses)
      transition(:fail_to_start, from: :pending, to: :error)
    end
  end

  rate_limit do
    backend(Flirtual.RateLimiter)
    action :start, limit: 5, per: :timer.minutes(15), key: &Flirtual.RateLimiter.per_actor/2
  end

  actions do
    defaults [:read]

    read :current do
      description "The user's latest Yoti check, brought up to date if it's unfinished."
      get? true
      argument :user_id, Flirtual.LegacyShortUUID, allow_nil?: false

      prepare {Flirtual.Accounts.Preparations.FilterByReference,
               argument: :user_id, field: :user_id}

      filter expr(provider == :yoti)
      prepare build(sort: [created_at: :desc], limit: 1)
      prepare Refresh.OnRead
    end

    create :start do
      description "Start a Yoti check; the user finishes it at `url`."
      argument :user_id, Flirtual.LegacyShortUUID, allow_nil?: false

      argument :methods, :atom,
        default: :recommended,
        constraints: [one_of: [:recommended, :alternative]]

      change relate_actor(:user, allow_nil?: false)
      change set_attribute(:provider, :yoti)
      change set_attribute(:status, :pending)
      change set_attribute(:threshold, @threshold)
      change Start
    end

    create :record_age_range do
      description """
      Record the age range Apple or Google reported for the actor; under 18 bans them until
      they pass an age check.
      """

      accept [:provider, :age_lower, :age_upper, :declaration]
      argument :user_id, Flirtual.LegacyShortUUID, allow_nil?: false

      validate attribute_in(:provider, [:apple, :android])

      change relate_actor(:user, allow_nil?: false)
      change set_attribute(:status, :complete)
      change set_attribute(:threshold, @threshold)
      change set_attribute(:completed_at, &Flirtual.Moderation.Standing.now/0)

      change fn changeset, _context ->
        Ash.Changeset.change_attribute(changeset, :region, changeset.context[:region])
      end

      change Flirtual.Moderation.AgeVerification.NormalizeDeclaration
      change Flirtual.Moderation.AgeVerification.BanUnderage
    end

    update :refresh do
      description "Bring a Yoti check up to date with what Yoti says of it."
      require_atomic? false
      change Refresh
      emit Signals, :age_verification_passed, dynamic?: true
    end

    update :open do
      description "Record the Yoti session a new check opened."
      accept [:session_id, :expires_at]
    end

    update :fail_to_start do
      change transition_state(:error)
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if expr(user_id == ^actor(:id))
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end

    policy action(:start) do
      description "a user banned as underage, who hasn't passed a check since"
      forbid_unless {Flirtual.Checks.ActorReferenced, argument: :user_id}
      authorize_if Required
    end

    policy action(:record_age_range) do
      authorize_if {Flirtual.Checks.ActorReferenced, argument: :user_id}
    end

    policy action([:refresh, :open, :fail_to_start]) do
      description "only moderation itself, from Yoti or the user's own request"
      forbid_if always()
    end
  end

  attributes do
    attribute :id, LegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      default: &Ash.UUID.generate/0,
      public?: true

    attribute :provider, :atom,
      constraints: [one_of: [:yoti, :apple, :android]],
      allow_nil?: false,
      public?: true

    attribute :status, :atom,
      constraints: [one_of: @statuses],
      allow_nil?: false,
      default: :pending,
      public?: true

    attribute :session_id, :string, public?: true
    attribute :method, :string, public?: true
    attribute :threshold, :integer, public?: true
    attribute :age, :integer, public?: true
    attribute :age_lower, :integer, public?: true, constraints: [min: 0, max: 150]
    attribute :age_upper, :integer, public?: true, constraints: [min: 0, max: 150]
    attribute :declaration, :string, public?: true, constraints: [max_length: 255]
    attribute :region, :string, public?: true
    attribute :evidence_id, :string, public?: true
    attribute :error_code, :string, public?: true
    attribute :expires_at, :utc_datetime, public?: true
    attribute :completed_at, :utc_datetime, public?: true

    create_timestamp :created_at, type: :utc_datetime, public?: true
    update_timestamp :updated_at, type: :utc_datetime, public?: true
  end

  relationships do
    belongs_to :user, Flirtual.Moderation.Standing do
      attribute_type LegacyShortUUID
      allow_nil? false
      public? true
    end
  end

  calculations do
    calculate :url,
              :string,
              fn records, _context ->
                Enum.map(records, fn record ->
                  if record.status in @unfinished and is_binary(record.session_id),
                    do: Flirtual.Yoti.user_view_url(record.session_id)
                end)
              end,
              load: [:status, :session_id],
              public?: true,
              description:
                "Where the user takes the check, while it's unfinished; add `locale` to its query for Yoti's pages in that language."
  end

  identities do
    identity :session_id, [:session_id], nils_distinct?: true
  end

  def threshold, do: @threshold
  def unfinished, do: @unfinished

  @doc "Whether the user ever passed a Yoti check."
  def passed?(user_id) do
    __MODULE__
    |> Ash.Query.filter(user_id == ^user_id and provider == :yoti and status == :complete)
    |> Ash.exists?(authorize?: false)
  end

  @doc "The user's latest passed check from each provider, for moderators."
  def completed_by_provider(user_id) do
    __MODULE__
    |> Ash.Query.filter(user_id == ^user_id and status == :complete)
    |> Ash.Query.sort(completed_at: :desc)
    |> Ash.read!(authorize?: false)
    |> Enum.uniq_by(& &1.provider)
    |> Enum.map(
      &Map.take(&1, [
        :provider,
        :status,
        :method,
        :declaration,
        :age_lower,
        :age_upper,
        :completed_at
      ])
    )
  end

  @doc "Whether the user must pass a check to lift their ban."
  def required?(user_id) do
    case Flirtual.Moderation.get_active_event!(user_id, :banned, authorize?: false) do
      %{reason_id: "underage"} -> not passed?(user_id)
      _ -> false
    end
  end
end
