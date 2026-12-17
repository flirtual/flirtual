defmodule Flirtual.Media.Image do
  @moduledoc """
  A profile picture, from its direct upload to its classification.

  1. `:create_upload` names an object key and signs a token for the browser to upload it to R2.
  2. `:set_profile_images` attaches uploaded keys to the actor's profile, orders them and
     removes what was left out.
  3. The upload worker (`apps/frontend/src/worker/queue/user-uploads`) writes the variants and
     reports them with `:record_variants`, as the image pipeline actor. Either of these two may
     come first; both upsert on `original_file`.
  4. Once an image has variants and a profile, the `:classify` trigger sends it to the
     classification service, stores its hash, and flags or removes it.

  Others only see an image once processing gives it an `external_id`; locally, where nothing
  processes uploads, everyone sees every image and its original file.
  """
  use Ash.Resource,
    domain: Flirtual.Media,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource, AshOban, AshRateLimiter]

  alias Flirtual.LegacyShortUUID
  alias Flirtual.Media.Classification
  alias Flirtual.Media.Image.{Actions, Changes, Checks, Preparations, Validations}
  alias Flirtual.Validations.ActsOn

  @unprocessed_visible? Mix.env() == :dev

  postgres do
    table "profile_images"
    repo Flirtual.Repo

    migration_types order: :integer,
                    blur_hash: {:varchar, 255},
                    spatial_id: {:varchar, 255},
                    author_id: {:varchar, 255},
                    author_name: {:varchar, 255},
                    world_id: {:varchar, 255},
                    world_name: {:varchar, 255},
                    suspended_url: {:varchar, 255}

    references do
      reference :profile, on_delete: :delete, match_type: :full
    end

    custom_indexes do
      index [:profile_id, :order]
      index [:world_id]
    end
  end

  field_policies do
    field_policy [
      :profile_id,
      :order,
      :external_id,
      :blur_hash,
      :spatial_id,
      :world_id,
      :world_name
    ] do
      authorize_if always()
    end

    field_policy :original_file do
      description "the owner and moderators; everyone locally"
      authorize_if {Flirtual.Checks.SelfOrModerator, owner: :profile_id}
      authorize_if AshOban.Checks.AshObanInteraction
      if @unprocessed_visible?, do: authorize_if(always())
    end

    field_policy [:created_at, :updated_at] do
      description "the owner and moderators"
      authorize_if {Flirtual.Checks.SelfOrModerator, owner: :profile_id}
    end

    field_policy [:author_id, :author_name] do
      description "moderators"
      authorize_if {Flirtual.Checks.ActorHasTag, tag: :moderator}
    end
  end

  oban do
    triggers do
      trigger :classify do
        action :classify
        queue :image_classification
        where expr(not is_nil(external_id) and not is_nil(profile_id))
        scheduler_cron false
        lock_for_update? false
        max_attempts 20
        worker_module_name Flirtual.Media.Image.AshOban.Worker.Classify
        scheduler_module_name Flirtual.Media.Image.AshOban.Scheduler.Classify
      end

      trigger :make_spatial do
        action :make_spatial
        queue :image_spatial
        where expr(is_nil(spatial_id))
        scheduler_cron false
        lock_for_update? false
        max_attempts 20
        # stereo2spatial naps when idle; give it up to an hour between attempts.
        backoff &Changes.MakeSpatial.backoff/1
        worker_module_name Flirtual.Media.Image.AshOban.Worker.MakeSpatial
        scheduler_module_name Flirtual.Media.Image.AshOban.Scheduler.MakeSpatial
      end
    end
  end

  rate_limit do
    backend(Flirtual.RateLimiter)

    action :create_upload,
      limit: 100,
      per: :timer.hours(12),
      key: &Flirtual.RateLimiter.per_actor/2
  end

  actions do
    defaults [:read]

    read :similar do
      description "Images on other profiles like this one, closest first."
      argument :image_id, LegacyShortUUID, allow_nil?: false
      prepare {Preparations.MatchHashes, from: :image}
    end

    read :matching do
      description "Images on any profile within the search distance of the hashes, closest first."
      argument :hashes, {:array, :integer}, allow_nil?: false
      prepare {Preparations.MatchHashes, from: :hashes}
    end

    read :in_world do
      description """
      Images taken in a VRChat world, on the 50 profiles that most recently added one, newest
      first.
      """

      argument :world_id, :string, allow_nil?: false, constraints: [min_length: 1]
      filter expr(world_id == ^arg(:world_id))
      prepare Preparations.InWorld
    end

    action :search, {:array, :struct} do
      description """
      Images on any profile like the given one: an upload, as base64 `data`, or one of our own
      image URLs.
      """

      constraints items: [instance_of: __MODULE__]
      argument :url, :string
      argument :data, :string, constraints: [max_length: 14_000_000]
      run Actions.Search
    end

    action :create_upload, :map do
      description "An object key to upload an image to, where to send it and the token for it."

      constraints fields: [
                    id: [type: :string, allow_nil?: false],
                    upload_url: [type: :string, allow_nil?: false],
                    upload_token: [type: :string, allow_nil?: false]
                  ]

      run Actions.CreateUpload
    end

    action :set_profile_images, {:array, :struct} do
      description """
      Sets the actor's profile images, in order: each item keeps an image by `id`, or attaches
      an upload by its `original_file`. Images left out are deleted, and so are ids no longer
      on the profile, as when another device deleted them meanwhile.
      """

      constraints items: [instance_of: __MODULE__]
      transaction? true

      argument :profile_id, Flirtual.LegacyShortUUID, allow_nil?: false

      argument :images, {:array, :map} do
        allow_nil? false

        constraints min_length: 1,
                    max_length: 15,
                    items: [
                      fields: [
                        id: [type: LegacyShortUUID],
                        original_file: [type: :uuid],
                        stereo: [type: :boolean],
                        author_id: [type: :string],
                        author_name: [type: :string],
                        world_id: [type: :string],
                        world_name: [type: :string]
                      ]
                    ]
      end

      run Actions.SetProfileImages
    end

    create :attach do
      description "Attaches an upload to the actor's profile, adopting its row if processing made one."
      accept [:original_file, :order, :author_id, :author_name, :world_id, :world_name]
      argument :stereo, :boolean, default: false

      upsert? true
      upsert_identity :original_file

      upsert_fields [
        :profile_id,
        :order,
        :author_id,
        :author_name,
        :world_id,
        :world_name,
        :updated_at
      ]

      # A retained hash row stays frozen, and someone else's upload stays theirs.
      upsert_condition expr(
                         is_nil(suspended_url) and
                           (is_nil(profile_id) or profile_id == ^actor(:id))
                       )

      validate Validations.Attachable
      change set_attribute(:profile_id, actor(:id))
      change Changes.Classify.Enqueue
      change Changes.MakeSpatial.Enqueue
    end

    update :reorder do
      accept [:order]
    end

    create :record_variants do
      description "Records the variants the upload worker wrote for an upload."
      accept [:original_file, :external_id, :blur_id, :blur_hash]

      upsert? true
      upsert_identity :original_file
      upsert_fields [:external_id, :blur_id, :blur_hash, :updated_at]
      upsert_condition expr(is_nil(suspended_url))

      change Changes.Classify.Enqueue
    end

    destroy :destroy do
      primary? true

      description """
      Deletes an image. A moderator deleting someone else's keeps a copy for the record, so a
      re-upload is caught.
      """

      require_atomic? false
      change Changes.RecordRemoval, where: [{ActsOn, whose: :others, owner: :profile_id}]
      change Changes.AfterRemoval
    end

    destroy :quarantine do
      description "Deletes an illegal image, keeping a copy in quarantine as the law requires."
      require_atomic? false
      change Changes.Quarantine
      change Changes.AfterRemoval
    end

    update :classify do
      description "Classifies a processed image, stores its hash, and flags or removes it."
      require_atomic? false
      change Changes.Classify
    end

    update :make_spatial do
      description "Converts a side-by-side stereo upload into a spatial (HEIC) image."
      require_atomic? false
      change Changes.MakeSpatial
    end

    update :retain_hash do
      description """
      Detaches a banned user's image from their deleted profile, keeping only its hash and where
      the ban was announced, so a re-upload of it is caught.
      """

      require_atomic? false
      argument :suspended_url, :string

      change set_attribute(:suspended_url, arg(:suspended_url))

      change fn changeset, _context ->
        Enum.reduce(
          [
            :profile_id,
            :order,
            :external_id,
            :blur_id,
            :author_id,
            :author_name,
            :world_id,
            :world_name
          ],
          changeset,
          &Ash.Changeset.force_change_attribute(&2, &1, nil)
        )
      end
    end
  end

  policies do
    bypass AshOban.Checks.AshObanInteraction do
      authorize_if always()
    end

    policy action_type(:read) do
      description "the owner and moderators; others once it is processed"
      authorize_if {Flirtual.Checks.SelfOrModerator, owner: :profile_id}

      if @unprocessed_visible?,
        do: authorize_if(always()),
        else: authorize_if(expr(not is_nil(external_id)))
    end

    policy action([:similar, :matching, :search]) do
      description "moderators"
      access_type :strict
      authorize_if {Flirtual.Checks.ActorHasTag, tag: :moderator}
    end

    policy action(:in_world) do
      description "moderators, and subscribers with an image of their own in the world"
      access_type :strict
      authorize_if {Flirtual.Checks.ActorHasTag, tag: :moderator}
      authorize_if Checks.SharesWorld
    end

    policy action([:create_upload, :attach]) do
      description "signed-in users, for their own profile"
      authorize_if Flirtual.Checks.SignedIn
    end

    policy action(:set_profile_images) do
      description "signed-in users, for their own profile"
      authorize_if {Flirtual.Checks.ActorReferenced, argument: :profile_id}
    end

    policy action(:reorder) do
      description "the owner"
      authorize_if expr(profile_id == ^actor(:id))
    end

    policy action(:destroy) do
      description "the owner, and moderators; never a banned account's retained hash"
      forbid_if expr(is_nil(profile_id))
      authorize_if expr(profile_id == ^actor(:id))
      authorize_if {Flirtual.Checks.ActorHasTag, tag: :moderator}
    end

    policy action(:quarantine) do
      description "moderators"
      authorize_if {Flirtual.Checks.ActorHasTag, tag: :moderator}
    end

    policy action(:record_variants) do
      description "the image pipeline"
      authorize_if Flirtual.Checks.ImagePipeline
    end

    policy action([:classify, :make_spatial, :retain_hash]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :id, LegacyShortUUID do
      primary_key? true
      allow_nil? false
      public? true
      default &LegacyShortUUID.generate/0
    end

    attribute :original_file, :string, allow_nil?: false, public?: true

    for field <- [
          :external_id,
          :blur_hash,
          :spatial_id,
          :author_id,
          :author_name,
          :world_id,
          :world_name
        ] do
      attribute field, :string, public?: true
    end

    attribute :blur_id, :string
    attribute :suspended_url, :string
    attribute :hash, :integer
    attribute :order, :integer, public?: true

    create_timestamp :created_at, type: :utc_datetime, public?: true
    update_timestamp :updated_at, type: :utc_datetime, public?: true
  end

  relationships do
    belongs_to :profile, Flirtual.Profiles.Profile do
      attribute_type LegacyShortUUID
      destination_attribute :user_id
      public? true
    end
  end

  calculations do
    calculate :distance,
              :integer,
              expr(
                fragment(
                  "(select min(bit_count((? # query)::bit(64))) from unnest(?::bigint[]) as query)",
                  hash,
                  ^arg(:hashes)
                )
              ) do
      description "The Hamming distance from this image's hash to the closest of `hashes`."
      argument :hashes, {:array, :integer}, allow_nil?: false
    end
  end

  identities do
    identity :original_file, [:original_file]
  end

  @doc "Max Hamming distance for the moderators' image search."
  def search_threshold, do: Classification.search_threshold()
end
