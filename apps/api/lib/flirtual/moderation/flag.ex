defmodule Flirtual.Moderation.Flag do
  @moduledoc """
  A pattern moderators flag: a word or phrase in what users write (`text`), an email domain
  (`email`), a username nobody may take (`username`) or a country (`country`) whose users and
  logins are flagged.
  """
  use Ash.Resource,
    domain: Flirtual.Moderation,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.LegacyShortUUID
  alias Flirtual.Checks

  @types [:text, :email, :username, :country]

  postgres do
    table "flags"
    repo Flirtual.Repo

    migration_types type: :citext, flag: :citext

    identity_index_names type_flag: "flags_type_flag_index"
  end

  actions do
    defaults [:read, :destroy]

    read :search do
      description "Flags of a type, or containing the search, most recently changed first."

      argument :type, :atom, constraints: [one_of: @types]
      argument :search, :string, default: "", constraints: [allow_empty?: true]

      argument :sort, :atom,
        default: :updated_at,
        constraints: [one_of: [:flag, :updated_at]]

      argument :order, :atom, default: :desc, constraints: [one_of: [:asc, :desc]]

      pagination offset?: true, default_limit: 15, max_page_size: 100, countable: false

      filter expr(is_nil(^arg(:type)) or type == ^arg(:type))
      filter expr(^arg(:search) == "" or contains(flag, ^arg(:search)))

      prepare fn query, _context ->
        Ash.Query.sort(query, [
          {Ash.Query.get_argument(query, :sort), Ash.Query.get_argument(query, :order)}
        ])
      end
    end

    read :matching do
      description "The flag of a type for exactly this, if there is one."
      get? true
      argument :type, :atom, allow_nil?: false, constraints: [one_of: @types]
      argument :flag, :ci_string, allow_nil?: false
      filter expr(type == ^arg(:type) and flag == ^arg(:flag))
    end

    read :in_text do
      description "The `text` flags that appear in the text as whole words, ignoring case."
      argument :text, :string, allow_nil?: false, constraints: [allow_empty?: true]

      filter expr(
               type == :text and
                 fragment(
                   "? ~* (? || ? || ?)",
                   ^arg(:text),
                   "(?<![[:alnum:]])",
                   flag,
                   "(?![[:alnum:]])"
                 )
             )
    end

    create :create do
      primary? true
      accept [:type, :flag]
      change Flirtual.Moderation.Changes.NormalizeCountryFlag
    end
  end

  policies do
    policy always() do
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end
  end

  attributes do
    attribute :id, LegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      default: &Ash.UUID.generate/0,
      public?: true

    attribute :type, :atom,
      allow_nil?: false,
      constraints: [one_of: @types],
      public?: true

    attribute :flag, :ci_string, allow_nil?: false, public?: true

    update_timestamp :updated_at, type: :utc_datetime, public?: true
  end

  identities do
    identity :type_flag, [:type, :flag]
  end
end
