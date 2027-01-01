defmodule Flirtual.Search.Profile do
  @moduledoc """
  A visible user's profile as matchmaking searches it, one Manticore document per user. Ids,
  tags and boost tokens are stored as 63-bit hashes (`Flirtual.Search.Document.hash/1`), dates
  as Unix seconds, and the user's own id in `uid`.

  Kept current by `user_changed`: each signal reindexes its user, or removes them once they're
  no longer visible. `:prospects` reads the people one user may meet, best first.
  """
  use Ash.Resource,
    domain: Flirtual.Search,
    data_layer: AshManticore.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshOban, AshRest.Resource]

  alias Flirtual.Search.{Document, Score}

  # A new name whenever the columns change, so each deploy creates and fills its own table.
  @table Application.compile_env!(:flirtual, [Flirtual.Search, :table])

  manticore do
    repo Flirtual.Search.Repo
    table @table
  end

  # Not `profile`, which names `Flirtual.Profiles.Profile` in the same OpenAPI document.
  rest do
    type "search_profile"
  end

  oban do
    scheduled_actions do
      # A missing or wiped index rebuilds itself; `Flirtual.Search.bootstrap/0` also runs it at
      # boot.
      schedule :reindex_if_empty, "*/5 * * * *" do
        action :reindex_if_empty
        queue :default
        worker_module_name Flirtual.Search.Profile.AshOban.ActionWorker.ReindexIfEmpty
        worker_opts unique: [period: 300, states: :incomplete]
      end
    end
  end

  actions do
    defaults [:read]

    read :prospects do
      description "The people a user may meet in a mode, best first."

      argument :viewer, :struct,
        allow_nil?: false,
        constraints: [instance_of: Flirtual.Accounts.User]

      argument :kind, Flirtual.Matchmaking.Kind, allow_nil?: false
      argument :fallback, :boolean, default: false
      argument :exclude_ids, {:array, :string}, default: []
      argument :size, :integer, allow_nil?: false
      prepare Flirtual.Search.Profile.Prospects
    end

    create :index do
      description "Writes a user's document, replacing the one stored."
      accept :*
      upsert? true
      upsert_fields :replace_all
    end

    update :reweigh do
      description "Sets how much this user's likes weigh, from how picky they've been lately."
      accept [:like_multiplier]
    end

    destroy :destroy do
      primary? true
    end

    action :sync do
      description "Reindexes each changed user, or removes them once they're no longer visible."
      # `user_changed` and `user_returned` signals, both carrying `user_id`.
      argument :signals, {:array, :struct}

      run fn input, _context ->
        input.arguments.signals |> Enum.map(& &1.user_id) |> Enum.uniq() |> Document.sync()
      end
    end

    action :remove do
      description "Removes users from the index."
      argument :user_ids, {:array, :string}, allow_nil?: false
      run fn input, _context -> Document.remove(input.arguments.user_ids) end
    end

    action :reindex_if_empty do
      description "Reindexes every user when the index holds nobody."
      run fn _input, _context -> Document.reindex_if_empty() end
    end

    action :explain, :map do
      description "For debugging: the plan for the actor's next queue refill, and whom it finds."
      argument :kind, Flirtual.Matchmaking.Kind, allow_nil?: false
      argument :fallback, :boolean, default: false
      run Flirtual.Search.Profile.Explain
    end

    action :document, :map do
      description "For debugging: a user's document before hashing, as it would be indexed."
      argument :user_id, :string, allow_nil?: false

      run fn input, _context ->
        with {:ok, user} <-
               Flirtual.Accounts.get_user(input.arguments.user_id,
                 load: Document.load(),
                 authorize?: false
               ),
             do: {:ok, Document.encode(user)}
      end
    end

    action :refresh_like_multiplier do
      description "Reweighs a user's likes by how picky they've been lately."
      argument :user_id, :string, allow_nil?: false
      run fn input, _context -> Document.refresh_like_multiplier(input.arguments.user_id) end
    end
  end

  policies do
    # Its own jobs: the scheduled reindex and the `user_changed` listener.
    bypass AshOban.Checks.AshObanInteraction do
      authorize_if always()
    end

    policy action(:explain) do
      authorize_if {Flirtual.Checks.ActorHasTag, tag: :debugger}
      authorize_if {Flirtual.Checks.ActorHasTag, tag: :admin}
    end

    policy action(:document) do
      authorize_if {Flirtual.Checks.ActorHasTag, tag: :debugger}
      authorize_if Flirtual.Search.Profile.OwnDocument
    end

    # Matchmaking's own bookkeeping; no route serves these.
    policy action([:read, :prospects, :index, :reweigh, :destroy, :remove]) do
      authorize_if always()
    end

    policy action(:refresh_like_multiplier) do
      authorize_if always()
    end

    policy action([:sync, :reindex_if_empty]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    integer_primary_key :id, writable?: true, generated?: false, public?: true

    attribute :uid, :string, allow_nil?: false, public?: true, constraints: [trim?: false]

    # Manticore's `int` is unsigned, so every integer is a signed `bigint`: personality poles
    # and the normalized timezone go negative.
    for name <-
          [:dob, :active_at, :agemin, :agemax, :openness, :conscientiousness] ++
            [:agreeableness, :country, :tz_norm] do
      attribute name, :integer, allow_nil?: false, default: 0, public?: true
    end

    for name <- [:tags, :tags_lf, :languages, :boosts] do
      attribute name, {:array, :integer}, allow_nil?: false, default: [], public?: true
    end

    for name <- [:nsfw, :hidden_from_nonvisible, :has_geo] do
      attribute name, :boolean, allow_nil?: false, default: false, public?: true
    end

    for name <- [:lat, :lon, :like_multiplier] do
      attribute name, :float, allow_nil?: false, default: 0.0, public?: true
    end
  end

  signals_in do
    from Flirtual.Accounts.Signals do
      on :user_changed, :sync,
        batch?: true,
        delivery: {AshOban.Signals, queue: :default, unique: false}

      on :user_returned, :sync_activity,
        action: :sync,
        batch?: true,
        delivery: {AshOban.Signals, queue: :default, unique: false}
    end
  end

  calculations do
    calculate :score, :float, Score do
      description "How well this person suits the viewer: the weighted sum of `factors`."
      argument :factors, {:array, :term}, allow_nil?: false
      argument :liked_me_ids, {:array, :string}, default: []
      argument :now, :integer, allow_nil?: false
    end
  end
end
