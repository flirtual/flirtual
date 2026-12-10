defmodule Flirtual.Moderation.Event do
  @moduledoc """
  The moderation log: every action on a user's standing, every flag and image removal, appeals,
  deletions and exit surveys. Lifting an action records its own event and stamps `revoked_at`
  on the one it lifts, so an event without one still stands. Moderators review flags and
  acknowledgements from the Mod Queue.

  There is no foreign key to users, so a banned account's record outlives it.
  """
  use Ash.Resource,
    domain: Flirtual.Moderation,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.LegacyShortUUID
  alias Flirtual.Checks
  alias Flirtual.Media.Image
  alias Flirtual.Moderation.Event.{ForgetUser, Queue, Related, Repeated, ReviewImageFlagsSilently}

  @types [
    :banned,
    :unbanned,
    :indef_shadowbanned,
    :unindef_shadowbanned,
    :warned,
    :warn_revoked,
    :warn_acknowledged,
    :payments_banned,
    :payments_unbanned,
    :image_removed,
    :image_quarantined,
    :flagged_keyword,
    :flagged_bio,
    :flagged_domain,
    :flagged_duplicate,
    :flagged_image,
    :flagged_duplicate_image,
    :subscription_transferred,
    :flagged_registered_underage,
    :flagged_honeypot,
    :flagged_age_range,
    :flagged_country,
    :appealed,
    :deleted,
    :exit_survey,
    :account_retained
  ]

  @admin_types [
    :deleted,
    :payments_banned,
    :payments_unbanned,
    :appealed,
    :exit_survey,
    :account_retained
  ]

  @anonymous_types [:exit_survey]

  @flag_types [
    :flagged_keyword,
    :flagged_bio,
    :flagged_domain,
    :flagged_duplicate,
    :flagged_image,
    :flagged_duplicate_image,
    :subscription_transferred,
    :flagged_registered_underage,
    :flagged_honeypot,
    :flagged_age_range,
    :flagged_country
  ]

  @reviewable_types [:warn_acknowledged | @flag_types]

  # What a duplicate flag can share besides a connection's id, as `details.type`.
  @duplicate_types [
    "display name",
    "username",
    "email",
    "IP address",
    "device ID",
    "APNS token",
    "FCM token",
    "Discord",
    "VRChat",
    "FaceTime"
  ]

  def types, do: @types
  def admin_types, do: @admin_types
  def anonymous_types, do: @anonymous_types
  def flag_types, do: @flag_types
  def reviewable_types, do: @reviewable_types
  def duplicate_types, do: @duplicate_types

  rest do
    type "moderation_event"
    load [:duplicate_bans, :ban, :warn, :images, :quarantine_url]
  end

  postgres do
    table "moderation_events"
    repo Flirtual.Repo

    migration_defaults details: "%{}", automatic: "false"

    custom_indexes do
      index ["user_id", "type", "created_at DESC"],
        name: "moderation_events_user_type_created_at_index"

      index ["type", "created_at DESC"], name: "moderation_events_type_created_at_index"
      index [:moderator_id]

      index [:user_id, :type],
        name: "moderation_events_active_index",
        where: "revoked_at IS NULL"
    end
  end

  field_policies do
    field_policy :user_id do
      description "everyone allowed the event, except on anonymous ones"
      authorize_if expr(type not in ^@anonymous_types)
    end

    field_policy :* do
      authorize_if always()
    end
  end

  actions do
    defaults [:read, :destroy]

    read :queue do
      description "The Mod Queue's events, newest or oldest first, after a cursor."

      argument :types, {:array, :atom}, constraints: [items: [one_of: @types]]
      argument :event_id, LegacyShortUUID
      argument :search, :string, default: "", constraints: [allow_empty?: true]
      argument :reason_ids, {:array, :string}, default: []

      argument :excluded_duplicate_types, {:array, :string},
        default: [],
        description:
          ~s(Duplicate flags to leave out, by the type they matched on, or "connections".)

      argument :reviewed, :boolean, default: false
      argument :order, :atom, default: :desc, constraints: [one_of: [:asc, :desc]]
      argument :cursor, :string

      pagination offset?: true, default_limit: 100, max_page_size: 1000, countable: false

      prepare Queue
    end

    read :for_user do
      description "A user's moderation history, newest first."
      argument :user_id, LegacyShortUUID, allow_nil?: false

      filter expr(user_id == ^arg(:user_id) and type not in ^@anonymous_types)
      prepare build(sort: [created_at: :desc, id: :desc], limit: 100)
    end

    read :active do
      description "The action of this type still standing on a user, if any."
      argument :user_id, LegacyShortUUID, allow_nil?: false
      argument :type, :atom, allow_nil?: false, constraints: [one_of: @types]

      get? true
      filter expr(user_id == ^arg(:user_id) and type == ^arg(:type) and is_nil(revoked_at))
      prepare build(sort: [created_at: :desc, id: :desc], limit: 1)
    end

    read :removed_images do
      description """
      Images moderators removed from this user's profile, and images quarantined from anyone's,
      with their perceptual hash, so a reupload is caught.
      """

      argument :user_id, LegacyShortUUID, allow_nil?: false

      filter expr(
               ((type == :image_removed and user_id == ^arg(:user_id)) or
                  type == :image_quarantined) and not automatic and
                 fragment("jsonb_typeof(?->'hash') = 'number'", details)
             )

      prepare build(sort: [created_at: :desc, id: :desc])
    end

    create :record do
      accept [:type, :user_id, :moderator_id, :reason_id, :message, :automatic, :details]
    end

    update :review do
      description "Mark a flag or an acknowledgement as seen."
      validate attribute_in(:type, @reviewable_types), message: "is not reviewable"
      change set_attribute(:reviewed_at, &Flirtual.Moderation.Standing.now/0)
      change set_attribute(:reviewed_by, actor(:id))
    end

    update :review_silently do
      description "Mark reviewed without telling anyone, when a moderation action takes care of it."
      argument :reviewer_id, LegacyShortUUID
      filter expr(is_nil(reviewed_at))
      change set_attribute(:reviewed_at, &Flirtual.Moderation.Standing.now/0)
      change set_attribute(:reviewed_by, arg(:reviewer_id))
    end

    update :revoke do
      argument :revoker_id, LegacyShortUUID
      change set_attribute(:revoked_at, &Flirtual.Moderation.Standing.now/0)
      change set_attribute(:revoked_by, arg(:revoker_id))
    end

    update :acknowledge do
      change set_attribute(:acknowledged_at, &Flirtual.Moderation.Standing.now/0)
    end

    action :repeated, :boolean do
      description "Whether the same flag was raised since the user last acknowledged a warning."
      argument :user_id, LegacyShortUUID, allow_nil?: false
      argument :type, :atom, allow_nil?: false, constraints: [one_of: @flag_types]
      argument :identity, :map, allow_nil?: false, default: %{}
      run Repeated
    end

    action :review_image_flags_silently do
      description "Mark an image's flags reviewed without telling anyone, once a moderator removes or quarantines it."
      argument :image_id, LegacyShortUUID, allow_nil?: false
      argument :reviewer_id, LegacyShortUUID
      run ReviewImageFlagsSilently
    end

    action :forget_user do
      description "Clear a self-deleted account's events, except quarantines."
      argument :user_id, LegacyShortUUID, allow_nil?: false
      run ForgetUser
    end
  end

  policies do
    policy action_type(:read) do
      description "moderators; admin events only to admins"
      forbid_unless {Checks.ActorHasTag, tag: :moderator}
      authorize_if {Checks.ActorHasTag, tag: :admin}
      authorize_if expr(type not in ^@admin_types)
    end

    policy action(:review) do
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end

    policy action([
             :record,
             :revoke,
             :acknowledge,
             :review_silently,
             :repeated,
             :review_image_flags_silently,
             :forget_user,
             :destroy
           ]) do
      description "only moderation itself, through its actions"
      forbid_if always()
    end
  end

  attributes do
    attribute :id, LegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      default: &Ash.UUID.generate/0,
      public?: true

    attribute :type, :atom, allow_nil?: false, constraints: [one_of: @types], public?: true
    attribute :user_id, LegacyShortUUID, public?: true
    attribute :moderator_id, LegacyShortUUID, public?: true
    attribute :reason_id, :string, public?: true
    attribute :message, :string, public?: true
    attribute :automatic, :boolean, allow_nil?: false, default: false, public?: true
    attribute :details, :map, allow_nil?: false, default: %{}, public?: true
    attribute :reviewed_at, :utc_datetime, public?: true
    attribute :reviewed_by, LegacyShortUUID, public?: true
    attribute :revoked_at, :utc_datetime, public?: true
    attribute :revoked_by, LegacyShortUUID, public?: true
    attribute :acknowledged_at, :utc_datetime, public?: true

    create_timestamp :created_at, type: :utc_datetime, public?: true
    update_timestamp :updated_at, type: :utc_datetime
  end

  calculations do
    calculate :duplicate_bans,
              {:array, :struct},
              {Related, field: :duplicate_bans},
              constraints: [items: [instance_of: __MODULE__]],
              public?: true,
              description: "Bans still standing on the accounts a duplicate flag names."

    calculate :ban, :struct, {Related, field: :ban},
      constraints: [instance_of: __MODULE__],
      public?: true,
      description: "The ban an appeal appeals, or an unban lifted."

    calculate :warn, :struct, {Related, field: :warn},
      constraints: [instance_of: __MODULE__],
      public?: true,
      description: "The warning an acknowledgement settled."

    calculate :images, {:array, :map}, {Related, field: :images},
      constraints: [
        items: [
          fields: [
            image: [type: :struct, constraints: [instance_of: Image], allow_nil?: false],
            user_id: [type: LegacyShortUUID, allow_nil?: false]
          ]
        ]
      ],
      public?: true,
      description: "The profile images the event concerns, with whose profile each is on."

    calculate :quarantine_url, :string, {Related, field: :quarantine_url},
      public?: true,
      description: "Where a quarantined image is kept, in Cloudflare's dashboard."
  end

  @doc false
  def now, do: DateTime.utc_now() |> DateTime.truncate(:second)
end
