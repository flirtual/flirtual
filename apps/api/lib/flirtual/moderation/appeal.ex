defmodule Flirtual.Moderation.Appeal do
  @moduledoc """
  A banned user's appeal of their ban, filed with moderators as a Freshdesk ticket. One per
  ban: a user banned again may appeal again.

  `status` is the lifecycle: `pending` until the ban it appeals is lifted, then `granted`.
  """
  use Ash.Resource,
    domain: Flirtual.Moderation,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource, AshStateMachine, AshRateLimiter]

  require Ash.Query

  alias Flirtual.AshLegacyShortUUID
  alias Flirtual.Checks
  alias Flirtual.Moderation.{Event, Signals, Standing}

  postgres do
    table "appeals"
    repo Flirtual.Repo

    migration_types status: :text

    references do
      reference :user, on_delete: :delete
    end

    custom_indexes do
      index [:user_id]
    end
  end

  state_machine do
    state_attribute(:status)
    initial_states([:pending])
    default_initial_state(:pending)

    transitions do
      transition(:grant, from: :pending, to: :granted)
    end
  end

  rate_limit do
    backend(Flirtual.RateLimiter)
    action :create, limit: 5, per: :timer.hours(24), key: &Flirtual.RateLimiter.per_actor/2
  end

  actions do
    defaults [:read]

    create :create do
      primary? true
      description "Appeal the ban the actor is under."
      accept [:message]

      validate string_length(:message, min: 16, max: 10_000)

      change relate_actor(:user, allow_nil?: false)
      change Flirtual.Moderation.Appeal.Changes.File, only_when_valid?: true
      emit Signals, :appeal_filed, fields: [appeal_id: :id]
    end

    update :grant do
      change transition_state(:granted)
    end

    action :grant_on_unban do
      description "Grant a user's pending appeals once their ban is lifted."
      argument :signal, Signals.StandingChanged, allow_nil?: false

      run fn input, _context ->
        signal = input.arguments.signal

        with {:ok, %Event{type: :unbanned}} <-
               Ash.get(Event, signal.event_id, authorize?: false) do
          __MODULE__
          |> Ash.Query.filter(user_id == ^signal.user_id and status == :pending)
          |> Ash.bulk_update(:grant, %{},
            authorize?: false,
            strategy: [:atomic, :stream],
            return_errors?: true
          )
          |> case do
            %Ash.BulkResult{status: :success} -> :ok
            %Ash.BulkResult{errors: errors} -> {:error, errors}
          end
        else
          {:ok, _} -> :ok
          error -> error
        end
      end
    end
  end

  policies do
    policy action(:create) do
      description "a banned user"
      authorize_if expr(not is_nil(^actor(:banned_at)))
    end

    policy action_type(:read) do
      authorize_if expr(user_id == ^actor(:id))
      authorize_if {Checks.ActorHasTag, tag: :admin}
    end

    policy action([:grant, :grant_on_unban]) do
      description "only when a ban is lifted"
      authorize_if Ash.Policy.Check.Builtins.signal_in(Signals, :standing_changed)
    end
  end

  attributes do
    attribute :id, AshLegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      default: &Ash.UUID.generate/0,
      public?: true

    attribute :status, :atom,
      constraints: [one_of: [:pending, :granted]],
      allow_nil?: false,
      default: :pending,
      public?: true

    attribute :message, :string,
      allow_nil?: false,
      public?: true,
      constraints: [trim?: true]

    attribute :ban_id, AshLegacyShortUUID,
      public?: true,
      description: "The ban event it appeals."

    create_timestamp :created_at, type: :utc_datetime, public?: true
    update_timestamp :updated_at, type: :utc_datetime, public?: true
  end

  relationships do
    belongs_to :user, Standing do
      attribute_type AshLegacyShortUUID
      allow_nil? false
      public? true
    end
  end

  signals_in do
    from Signals do
      on :standing_changed, :grant_on_unban, action: :grant_on_unban
    end
  end

  @doc "Whether the user appealed the ban event `ban_id`."
  def appealed?(user_id, ban_id) do
    __MODULE__
    |> Ash.Query.filter(user_id == ^user_id and ban_id == ^ban_id)
    |> Ash.exists?(authorize?: false)
  end
end
