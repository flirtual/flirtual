defmodule Flirtual.ModerationEvent do
  use Flirtual.Schema

  import Ecto.Changeset
  import Ecto.Query

  alias Flirtual.{LegacyShortUUID, ModerationEvent, Repo, User}
  alias Flirtual.User.Profile.Image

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
    :exit_survey
  ]

  schema "moderation_events" do
    field(:type, Ecto.Enum, values: @types)

    belongs_to(:user, User)
    belongs_to(:moderator, User)
    field(:reason_id, :string)

    field(:message, :string)
    field(:automatic, :boolean, default: false)
    field(:details, :map, default: %{})

    field(:reviewed_at, :utc_datetime)
    belongs_to(:reviewer, User, foreign_key: :reviewed_by)

    field(:revoked_at, :utc_datetime)
    belongs_to(:revoker, User, foreign_key: :revoked_by)

    field(:acknowledged_at, :utc_datetime)

    field(:related, :map, virtual: true)

    timestamps()
  end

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

  def types, do: @types

  def default_assoc, do: []

  @fields [
    :type,
    :user_id,
    :moderator_id,
    :reason_id,
    :message,
    :automatic,
    :details,
    :reviewed_at,
    :reviewed_by,
    :revoked_at,
    :revoked_by,
    :acknowledged_at
  ]

  def changeset(%ModerationEvent{} = event, attrs) do
    event
    |> cast(attrs, @fields)
    |> validate_required([:type])
    |> foreign_key_constraint(:user_id)
    |> foreign_key_constraint(:moderator_id)
    |> foreign_key_constraint(:reviewed_by)
    |> foreign_key_constraint(:revoked_by)
  end

  def create(type, attrs \\ %{}) when type in @types do
    %ModerationEvent{}
    |> changeset(normalize(attrs) |> Map.put(:type, type))
    |> Repo.insert()
  end

  @associations %{
    user: :user_id,
    moderator: :moderator_id,
    reason: :reason_id
  }

  # Call sites hand over whole structs, since that is what they already hold.
  defp normalize(attrs) do
    Map.new(attrs, fn {key, value} ->
      case Map.fetch(@associations, key) do
        {:ok, field} -> {field, value && value.id}
        :error -> {key, value}
      end
    end)
  end

  # An identical flag since the user last acknowledged a warning. Lists compare as sets.
  def repeated?(user_id, type, identity) when is_binary(user_id) and type in @flag_types do
    identity = identity |> Jason.encode!() |> Jason.decode!()

    acknowledged_at =
      ModerationEvent
      |> where(user_id: ^user_id, type: :warn_acknowledged)
      |> select([event], max(event.created_at))
      |> Repo.one()

    ModerationEvent
    |> where(user_id: ^user_id, type: ^type)
    |> then(
      &if(acknowledged_at,
        do: where(&1, [event], event.created_at > ^acknowledged_at),
        else: &1
      )
    )
    |> where([event], fragment("? @> ?", event.details, type(^identity, :map)))
    |> then(
      &Enum.reduce(identity, &1, fn {key, value}, query ->
        where(
          query,
          [event],
          fragment(
            "? @> jsonb_build_object(?::text, ? -> ?::text)",
            type(^%{key => value}, :map),
            ^key,
            event.details,
            ^key
          )
        )
      end)
    )
    |> Repo.exists?()
  end

  # Clear events for self-deleted account, except quarantines.
  def delete_user_events(user_id) when is_binary(user_id) do
    events =
      ModerationEvent
      |> where([event], event.user_id == ^user_id and event.type != :image_quarantined)

    retained =
      events
      |> select([event], fragment("?->>'image_url'", event.details))
      |> Repo.all()
      |> Enum.map(&Image.retained_object/1)
      |> Enum.reject(&is_nil/1)

    with {:ok, _} <- Image.queue_delete_objects(retained) do
      Repo.delete_all(events)
      :ok
    end
  end

  # Images removed from this user's profile, and images quarantined from anyone's. Not
  # including automatic removals.
  def removed_images(user_id) when is_binary(user_id) do
    ModerationEvent
    |> where(
      [event],
      (event.type == :image_removed and event.user_id == ^user_id) or
        event.type == :image_quarantined
    )
    |> where([event], not event.automatic)
    |> where([event], fragment("jsonb_typeof(?->'hash') = 'number'", event.details))
    |> order_by([event], desc: event.created_at, desc: event.id)
    |> Repo.all()
  end

  # The action of this type still standing, if any: lifting one revokes its event.
  def active(user_id, type) when is_binary(user_id) and type in @types do
    where_user_types(user_id, [type])
    |> where_active()
    |> order_by([event], desc: event.created_at, desc: event.id)
    |> limit(1)
    |> preload(^default_assoc())
    |> Repo.one()
  end

  def duplicate_types, do: @duplicate_types

  # Backfilled events hold the image's id as a plain UUID.
  def review_removed_image(image_id, reviewer) when is_binary(image_id) do
    {:ok, uuid} = LegacyShortUUID.dump(image_id)

    ModerationEvent
    |> where([event], event.type == :flagged_image)
    |> where(
      [event],
      fragment("?->>'image_id'", event.details) in ^[image_id, Ecto.UUID.load!(uuid)]
    )
    |> review_all(reviewer)
  end

  defp review_all(query, reviewer) do
    query
    |> where([event], is_nil(event.reviewed_at))
    |> Repo.update_all(
      set: [
        reviewed_at: now(),
        reviewed_by: if(match?(%User{}, reviewer), do: reviewer.id, else: nil),
        updated_at: now()
      ]
    )
  end

  def where_active(query), do: where(query, [event], is_nil(event.revoked_at))

  defp where_user_types(user_id, types) do
    ModerationEvent
    |> where([event], event.user_id == ^user_id and event.type in ^types)
  end

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second)
end

defimpl Jason.Encoder, for: Flirtual.ModerationEvent do
  use Flirtual.Encoder,
    only: [
      :id,
      :type,
      :user_id,
      :moderator_id,
      :reason_id,
      :message,
      :automatic,
      :details,
      :reviewed_at,
      :reviewed_by,
      :revoked_at,
      :revoked_by,
      :acknowledged_at,
      :related,
      :created_at
    ]
end
