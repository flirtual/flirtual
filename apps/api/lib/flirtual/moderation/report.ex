defmodule Flirtual.Moderation.Report do
  @moduledoc """
  A user's report of another, with a reason and optional message and screenshots. Reporting
  someone also blocks them, and a second reporter's report hides them (an automatic shadowban)
  until moderators review enough of the reports against them.

  `status` is the lifecycle: `open` until a moderator reviews it, then `reviewed`. Nobody,
  moderators included, can see or review a report against themselves.
  """
  use Ash.Resource,
    domain: Flirtual.Moderation,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource, AshStateMachine]

  require Ash.Query

  alias Flirtual.LegacyShortUUID
  alias Flirtual.Checks
  alias Flirtual.Data.ReportReason
  alias Flirtual.Errors.InvalidInput
  alias Flirtual.Moderation.{Signals, Standing}
  alias Flirtual.Moderation.Report.{AfterFiling, AfterReview, ConversationId, Queue}

  rest do
    load [:conversation_id]
  end

  postgres do
    table "reports"
    repo Flirtual.Repo

    migration_types status: :text, images: {:array, {:varchar, 255}}
    migration_defaults status: ~S("open"), images: "[]"

    check_constraints do
      check_constraint :status, "reports_status_matches_reviewed_at",
        check: "(status = 'reviewed') = (reviewed_at IS NOT NULL)"
    end

    references do
      reference :user, on_delete: :nilify
      reference :target, on_delete: :nilify
    end

    custom_indexes do
      index [:target_id]
    end
  end

  state_machine do
    state_attribute(:status)
    initial_states([:open])
    default_initial_state(:open)

    transitions do
      transition(:review, from: :open, to: :reviewed)
      transition(:review_silently, from: :open, to: :reviewed)
    end
  end

  actions do
    defaults [:read]

    read :queue do
      description "The Mod Queue's reports, newest or oldest first, after a cursor."

      argument :target_id, LegacyShortUUID
      argument :user_id, LegacyShortUUID
      argument :search, :string, default: "", constraints: [allow_empty?: true]
      argument :reason_ids, {:array, :string}, default: []
      argument :reviewed, :boolean, default: false
      argument :indef_shadowbanned, :boolean, default: false
      argument :order, :atom, default: :desc, constraints: [one_of: [:asc, :desc]]
      argument :cursor, :string

      pagination offset?: true, default_limit: 1000, max_page_size: 1000, countable: false

      prepare Queue
    end

    create :create do
      primary? true
      description "Report a user, which also blocks them."
      accept [:target_id, :reason_id, :message, :images]
      require_attributes [:target_id]

      change relate_actor(:user, allow_nil?: false)

      validate {Flirtual.Moderation.Validations.Entry, attribute: :reason_id, of: ReportReason}

      # Only once the actor is related: without one, there is no self to compare.
      validate fn changeset, context ->
                 if Ash.Changeset.get_attribute(changeset, :target_id) == context.actor.id,
                   do:
                     {:error,
                      InvalidInput.exception(
                        field: :target_id,
                        code: :cannot_report_self
                      )},
                   else: :ok
               end,
               only_when_valid?: true

      change AfterFiling
      emit Signals, :report_filed, fields: [report_id: :id]
    end

    update :review do
      description "Mark the report reviewed; the last of them lifts an automatic shadowban."
      require_atomic? false

      change transition_state(:reviewed)
      change set_attribute(:reviewed_at, &Standing.now/0)
      change AfterReview
      emit Signals, :report_reviewed, dynamic?: true
    end

    update :review_silently do
      description "Mark reviewed without telling anyone, as a ban does with its reports."
      change transition_state(:reviewed)
      change set_attribute(:reviewed_at, &Standing.now/0)
    end

    action :review_all_against, :integer do
      description "Review every open report against a user; answers how many there were."
      argument :target_id, LegacyShortUUID, allow_nil?: false
      transaction? true

      run fn input, context ->
        target_id = input.arguments.target_id

        __MODULE__
        |> Ash.Query.for_read(:read, %{}, Ash.Context.to_opts(context))
        |> Ash.Query.filter(target_id == ^target_id and status == :open)
        |> Ash.read!()
        |> Enum.reduce_while({:ok, 0}, fn report, {:ok, count} ->
          case Ash.update(report, %{}, [action: :review] ++ Ash.Context.to_opts(context)) do
            {:ok, _} -> {:cont, {:ok, count + 1}}
            error -> {:halt, error}
          end
        end)
      end
    end
  end

  policies do
    policy action_type([:read, :update]) do
      description "nobody can see or review a report against themselves"
      forbid_if expr(target_id == ^actor(:id))
      authorize_if always()
    end

    policy action_type(:read) do
      description "the reporter, and moderators"
      authorize_if expr(user_id == ^actor(:id))
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end

    policy action(:queue) do
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end

    policy action(:create) do
      authorize_if actor_present()
    end

    policy action([:review, :review_all_against]) do
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end

    policy action(:review_silently) do
      description "only moderation itself, when a ban marks the reports reviewed"
      forbid_if always()
    end
  end

  attributes do
    attribute :id, LegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      default: &Ash.UUID.generate/0,
      public?: true

    attribute :status, :atom,
      constraints: [one_of: [:open, :reviewed]],
      allow_nil?: false,
      default: :open,
      public?: true

    attribute :reason_id, :string, allow_nil?: false, public?: true

    attribute :message, :string,
      allow_nil?: false,
      default: "",
      public?: true,
      constraints: [max_length: 10_000, trim?: false, allow_empty?: true]

    attribute :images, {:array, :string}, default: [], public?: true
    attribute :reviewed_at, :utc_datetime, public?: true

    create_timestamp :created_at, type: :utc_datetime, public?: true
    update_timestamp :updated_at, type: :utc_datetime, public?: true
  end

  relationships do
    belongs_to :user, Standing do
      attribute_type LegacyShortUUID
      public? true
      description "Who filed the report; null once they delete their account."
    end

    belongs_to :target, Standing do
      attribute_type LegacyShortUUID
      attribute_writable? true
      public? true
      description "Who it reports; null once they delete their account."
    end
  end

  calculations do
    calculate :conversation_id, :string, ConversationId,
      public?: true,
      description:
        "The conversation between its two people; null once either deletes their account."
  end

  @doc "Whether `user_id` has an unreviewed report against `target_id`."
  def open?(user_id, target_id) do
    __MODULE__
    |> Ash.Query.filter(user_id == ^user_id and target_id == ^target_id and status == :open)
    |> Ash.exists?(authorize?: false)
  end
end
