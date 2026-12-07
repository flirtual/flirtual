defmodule AshRest.Test.Blog do
  @moduledoc false
  use Ash.Domain, otp_app: :ash_rest, extensions: [AshRest.Domain]

  rest do
    routes do
      base_route "/authors", AshRest.Test.Author do
        get :read
        index :read, cache_control: "public, max-age=60"
        patch :nickname_from_email, route: "/:id/nickname-from-email"
        patch :edit_posts, route: "/:id/posts", answer: :posts
        put :tag, route: "/:id/tags", body: :tags, answer: [:nickname]
        post :sign_in, route: "/sign-in", on_success: {AshRest.Test.Blog, :sign_in_as, []}
        post :find, route: "/find"
        get :directory, route: "/directory"
      end

      base_route "/posts", AshRest.Test.Post do
        # Declared before `/featured` on purpose: the fixed segment must still win.
        get :read
        get :featured, route: "/featured"
        index :paged
        get :by_slug, route: "/by-slug/:slug"

        index :by_slugs,
          route: "/by-slugs",
          cache_control: {AshRest.Test.Blog, :cache_control, []}

        get :broken, route: "/broken"
        index :mine, route: "/mine"
        post :create, on_success: {AshRest.Test.Blog, :stamp, ["x-created"]}
        patch :update
        delete :destroy
        post :word_count, route: "/word-count"
        post :file_names, route: "/file-names"

        get :word_count,
          route: "/word-count",
          operation_id: "countWords",
          cache_control: {AshRest.Test.Blog, :cache_control, ["immutable"]}

        get :word_stats, route: "/word-stats"
        get :word_ends, route: "/word-ends"
        post :touch, route: "/:id/touch", on_success: {AshRest.Test.Blog, :stamp, ["x-touched"]}
        patch :pin, route: "/:id/pin"
        delete :purge, route: "/:id/purge"
      end

      base_route "/articles", AshRest.Test.Post do
        param :post_id
        get :read, operation_id: "getArticle"
        patch :update, operation_id: "updateArticle"
      end

      base_route "/members", AshRest.Test.Member do
        param :reference

        get :by_reference, route: "/:reference"
        patch :rename, route: "/:reference", read_action: :by_reference
        delete :destroy, route: "/:reference", read_action: :by_reference

        put :rename,
          route: "/:reference/name",
          read_action: :by_reference,
          operation_id: "setMemberName"

        delete :clear_name, route: "/:reference/name", read_action: :by_reference
        post :add_nickname, route: "/:reference/nicknames", read_action: :by_reference
      end
    end
  end

  # Cached for as many seconds as the request names slugs, or words to count.
  def cache_control(%Ash.Query{} = query),
    do: "public, max-age=#{length(Ash.Query.get_argument(query, :slugs))}"

  def cache_control(%Ash.ActionInput{} = input, directive),
    do:
      "public, max-age=#{input |> Ash.ActionInput.get_argument(:text) |> String.split() |> length()}, #{directive}"

  # Answers with what the write returned in a header: its slug, or `nothing`.
  def stamp(conn, result, header),
    do: Plug.Conn.put_resp_header(conn, header, (result && result.slug) || "nothing")

  # Answers as the author a sign-in returned, as a session would from then on.
  def sign_in_as(conn, author), do: Ash.PlugHelpers.set_actor(conn, author)

  resources do
    resource AshRest.Test.Author
    resource AshRest.Test.Post
    resource AshRest.Test.Member
  end
end

defmodule AshRest.Test.MemberRef do
  @moduledoc false
  # A member by id, or `me` for the actor.
  use Ash.Type.NewType,
    subtype_of: :union,
    constraints: [
      types: [
        me: [type: :atom, constraints: [one_of: [:me]]],
        id: [type: :uuid]
      ]
    ]
end

defmodule AshRest.Test.Member do
  @moduledoc false
  # Found by a read's argument, as a path may name the actor rather than an id.
  use Ash.Resource,
    domain: AshRest.Test.Blog,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshRest.Resource]

  actions do
    defaults [:read, :destroy, create: [:name]]

    read :by_reference do
      get? true
      argument :reference, AshRest.Test.MemberRef, allow_nil?: false

      prepare fn query, context ->
        require Ash.Query

        case {Ash.Query.get_argument(query, :reference), context.actor} do
          {%Ash.Union{type: :me}, nil} ->
            Ash.Query.filter(query, false)

          {%Ash.Union{type: :me}, actor} ->
            Ash.Query.filter(query, id == ^actor.id)

          {%Ash.Union{value: id}, _actor} ->
            Ash.Query.filter(query, id == ^id)
        end
      end
    end

    update :rename, accept: [:name]

    update :clear_name do
      change set_attribute(:name, nil)
    end

    update :add_nickname do
      argument :nickname, :string, allow_nil?: false
      require_atomic? false

      change fn changeset, _context ->
        nickname = Ash.Changeset.get_argument(changeset, :nickname)
        Ash.Changeset.change_attribute(changeset, :name, changeset.data.name <> " " <> nickname)
      end
    end
  end

  attributes do
    uuid_primary_key :id, public?: true
    attribute :name, :string, public?: true
  end
end

defmodule AshRest.Test.Patterned do
  @moduledoc false
  # A string type that documents its `pattern` constraint, for the OpenAPI document.
  use Ash.Type

  @impl true
  def constraints, do: [pattern: [type: :string]]
  @impl true
  def storage_type(_), do: :string
  @impl true
  def cast_input(value, _) when is_binary(value) or is_nil(value), do: {:ok, value}
  def cast_input(_, _), do: :error
  @impl true
  def cast_stored(value, _), do: {:ok, value}
  @impl true
  def dump_to_native(value, _), do: {:ok, value}

  def json_schema(constraints), do: %{type: :string, pattern: constraints[:pattern]}
end

defmodule AshRest.Test.Slug do
  @moduledoc false
  use Ash.Type.NewType, subtype_of: AshRest.Test.Patterned, constraints: [pattern: "^[a-z-]+$"]
end

defmodule AshRest.Test.Author do
  @moduledoc false
  use Ash.Resource,
    domain: AshRest.Test.Blog,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  rest do
    load [:name_length, :is_actor]
    includes posts: []
  end

  actions do
    defaults [:read, create: [:name, :email, :nickname]]

    update :edit_posts do
      require_atomic? false
      argument :posts, {:array, :map}, allow_nil?: false
      argument :notes, :map

      change manage_relationship(:posts,
               on_match: {:update, :update},
               on_no_match: :error,
               on_missing: :ignore
             )
    end

    update :tag do
      require_atomic? false
      argument :tags, {:array, :string}, allow_nil?: false

      change fn changeset, _context ->
        tags = Ash.Changeset.get_argument(changeset, :tags)
        Ash.Changeset.change_attribute(changeset, :nickname, Enum.join(tags, ","))
      end
    end

    update :nickname_from_email do
      require_atomic? false

      change fn changeset, _context ->
        Ash.Changeset.change_attribute(changeset, :nickname, changeset.data.email)
      end
    end

    action :find, :union do
      constraints types: [
                    author: [type: :struct, constraints: [instance_of: __MODULE__]],
                    missing: [type: :map, constraints: [fields: [name: [type: :string]]]]
                  ]

      argument :name, :string, allow_nil?: false

      run fn input, _context ->
        require Ash.Query
        name = input.arguments.name

        case __MODULE__ |> Ash.Query.filter(name == ^name) |> Ash.read_one(authorize?: false) do
          {:ok, nil} -> {:ok, %Ash.Union{type: :missing, value: %{name: name}}}
          {:ok, author} -> {:ok, %Ash.Union{type: :author, value: author}}
        end
      end
    end

    action :directory, :map do
      constraints fields: [
                    authors: [
                      type: {:array, :struct},
                      constraints: [items: [instance_of: __MODULE__]],
                      allow_nil?: false
                    ],
                    next: [type: :string]
                  ]

      run fn _input, _context ->
        {:ok, %{authors: Ash.read!(__MODULE__, authorize?: false), next: nil}}
      end
    end

    action :sign_in, :struct do
      constraints instance_of: __MODULE__
      argument :name, :string, allow_nil?: false

      run fn input, _context ->
        require Ash.Query
        name = input.arguments.name
        __MODULE__ |> Ash.Query.filter(name == ^name) |> Ash.read_one(authorize?: false)
      end
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if always()
    end

    policy action([:sign_in, :find, :directory]) do
      authorize_if always()
    end

    policy action([:nickname_from_email, :edit_posts, :tag]) do
      authorize_if always()
    end

    policy action_type(:create) do
      authorize_if always()
    end
  end

  field_policies do
    field_policy [:name, :nickname, :name_length, :unsent, :is_actor] do
      authorize_if always()
    end

    field_policy :email do
      description "the author"
      authorize_if expr(id == ^actor(:id))
    end
  end

  attributes do
    uuid_primary_key :id, public?: true
    attribute :name, :string, allow_nil?: false, public?: true
    attribute :email, :string, public?: true
    attribute :nickname, :string, public?: true
  end

  relationships do
    has_many :posts, AshRest.Test.Post, public?: true
  end

  calculations do
    calculate :name_length, :integer, expr(string_length(name)), public?: true
    calculate :unsent, :integer, expr(1), public?: true
    calculate :is_actor, :boolean, expr(id == ^actor(:id)), public?: true
  end
end

defmodule AshRest.Test.WordStats do
  @moduledoc false
  use Ash.TypedStruct

  typed_struct do
    field :count, :integer, allow_nil?: false
    field :longest, :string, allow_nil?: false
    field :repeated, :string
  end
end

defmodule AshRest.Test.Post do
  @moduledoc false
  alias AshRest.Test.SecretError

  use Ash.Resource,
    domain: AshRest.Test.Blog,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  rest do
    includes [:author]
  end

  actions do
    defaults [:read, :destroy, create: [:title, :slug, :published, :summary, :author_id]]

    update :update do
      accept [:title, :summary, :published]
    end

    action :word_count, :integer do
      argument :text, :string, allow_nil?: false
      run fn input, _context -> {:ok, length(String.split(input.arguments.text))} end
    end

    action :word_stats, AshRest.Test.WordStats do
      argument :text, :string, allow_nil?: false

      run fn input, _context ->
        words = String.split(input.arguments.text)
        longest = Enum.max_by(words, &String.length/1)
        {:ok, %AshRest.Test.WordStats{count: length(words), longest: longest}}
      end
    end

    action :word_ends, :struct do
      constraints fields: [first: [type: :string], last: [type: :string]]
      argument :text, :string, allow_nil?: false

      run fn input, _context ->
        case String.split(input.arguments.text) do
          [first] -> {:ok, %{first: first, last: nil}}
          words -> {:ok, %{first: hd(words), last: List.last(words)}}
        end
      end
    end

    action :file_names, {:array, :string} do
      argument :files, {:array, :file}, allow_nil?: false
      argument :prefix, :string, default: ""

      run fn input, _context ->
        {:ok,
         Enum.map(input.arguments.files, fn file ->
           {:ok, name} = Ash.Type.File.filename(file)
           input.arguments.prefix <> name
         end)}
      end
    end

    action :touch do
      argument :id, :uuid, allow_nil?: false
      run fn _input, _context -> :ok end
    end

    action :pin do
      argument :id, :uuid, allow_nil?: false
      run fn _input, _context -> :ok end
    end

    action :purge, :integer do
      argument :id, :uuid, allow_nil?: false
      argument :reason, :string, allow_nil?: false
      run fn input, _context -> {:ok, String.length(input.arguments.reason)} end
    end

    read :paged do
      pagination offset?: true, required?: false
    end

    read :featured do
      get? true
      filter expr(slug == "out")
    end

    read :by_slug do
      argument :slug, :string, allow_nil?: false, constraints: [max_length: 8]
      filter expr(slug == ^arg(:slug))
    end

    read :by_slugs do
      argument :slugs, {:array, :string}, allow_nil?: false
      filter expr(slug in ^arg(:slugs))
    end

    read :mine do
      filter expr(author_id == ^actor(:id))
    end

    read :broken do
      prepare fn query, _context ->
        Ash.Query.add_error(query, SecretError.exception([]))
      end
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if expr(published == true)
      authorize_if expr(author_id == ^actor(:id))
    end

    policy action_type([:create, :action]) do
      authorize_if always()
    end

    policy action_type([:update, :destroy]) do
      authorize_if expr(author_id == ^actor(:id))
    end
  end

  attributes do
    uuid_primary_key :id, public?: true
    attribute :title, :string, allow_nil?: false, public?: true
    attribute :summary, :string, public?: true
    attribute :slug, AshRest.Test.Slug, allow_nil?: false, public?: true
    attribute :published, :boolean, allow_nil?: false, default: false, public?: true
  end

  relationships do
    belongs_to :author, AshRest.Test.Author, public?: true, attribute_public?: true
    # Public, but not in `includes`, so never sent.
    belongs_to :editor, AshRest.Test.Author, public?: true
  end
end

defmodule AshRest.Test.Clash do
  @moduledoc false
  # Two routed resources under one schema name, which the OpenAPI document must refuse.
  use Ash.Domain, otp_app: :ash_rest, extensions: [AshRest.Domain]

  rest do
    routes do
      base_route "/a", AshRest.Test.ClashA do
        get :read
      end

      base_route "/b", AshRest.Test.ClashB do
        get :read, operation_id: "getOtherClash"
      end
    end
  end

  resources do
    resource AshRest.Test.ClashA
    resource AshRest.Test.ClashB
  end
end

for name <- [AshRest.Test.ClashA, AshRest.Test.ClashB] do
  defmodule name do
    @moduledoc false
    use Ash.Resource,
      domain: AshRest.Test.Clash,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshRest.Resource]

    rest do
      type "clash"
    end

    actions do
      defaults [:read]
    end

    attributes do
      uuid_primary_key :id, public?: true
    end
  end
end

defmodule AshRest.Test.Shelf do
  @moduledoc false
  # Another domain with a `/posts/:id`, listed before the blog in `ShelfRouter`.
  use Ash.Domain, otp_app: :ash_rest, extensions: [AshRest.Domain]

  rest do
    routes do
      base_route "/posts", AshRest.Test.Shelved do
        get :read
      end
    end
  end

  resources do
    resource AshRest.Test.Shelved
  end
end

defmodule AshRest.Test.Shelved do
  @moduledoc false
  use Ash.Resource,
    domain: AshRest.Test.Shelf,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshRest.Resource]

  rest do
    type "shelved"
  end

  actions do
    defaults [:read]
  end

  attributes do
    uuid_primary_key :id, public?: true
  end
end

defmodule AshRest.Test.SlotTaken do
  @moduledoc false
  @derive {AshRest.ToRestError, status: 409, code: "slot_taken", fields: [:starts_at]}
  use Splode.Error, class: :invalid

  def message(_), do: "That slot is taken"
end

defmodule AshRest.Test.SecretError do
  @moduledoc false
  use Splode.Error, class: :invalid

  def message(_error), do: "connection to db.internal:5432 refused"
end

defmodule AshRest.Test.Router do
  @moduledoc false
  use AshRest.Router,
    otp_app: :ash_rest,
    domains: [AshRest.Test.Blog],
    open_api: "/open_api",
    title: "Blog",
    max_body_length: 1_000
end

defmodule AshRest.Test.ShelfRouter do
  @moduledoc false
  use AshRest.Router, otp_app: :ash_rest, domains: [AshRest.Test.Shelf, AshRest.Test.Blog]
end
