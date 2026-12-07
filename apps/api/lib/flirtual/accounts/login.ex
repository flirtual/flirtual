defmodule Flirtual.Accounts.Login do
  @moduledoc """
  A sign-in attempt: whose account it was for, if any, how, from where (the `ip`, `region` and
  `platform` in the action's context, as `FlirtualWeb.Utilities.origin/1` gives them), and how
  it went. Where an account signed in successfully is trusted; a password sign-in from anywhere
  else waits on an emailed code (`Flirtual.Accounts.Verification`).

  Only the API records and reads these, never on someone's behalf, and nothing routes here.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  require Ash.Query

  alias Flirtual.Accounts.{Session, User}
  alias Flirtual.Accounts.Changes.{CheckLoginOrigin, RecordPlatforms, SetOrigin}
  alias Flirtual.Accounts.Login.Status
  alias Flirtual.Accounts.Verification
  alias Flirtual.Connections.Providers
  alias Flirtual.{Features, Notify}
  alias Flirtual.Moderation.Screening

  @methods [:email, :phone, :apple, :discord, :google]

  @doc "The ways to sign in that are turned on and configured, as `getConfig` lists them."
  def providers, do: Enum.filter(@methods, &(Features.login?(&1) and configured?(&1)))

  defp configured?(:email), do: true
  defp configured?(:phone), do: Notify.configured?()

  defp configured?(type),
    do: Providers.enabled?(type) and Providers.module!(type).configured?()

  postgres do
    table "logins"
    repo Flirtual.Repo

    references do
      reference :user, on_delete: :delete
      reference :session, on_delete: :nilify
    end

    custom_indexes do
      index [:user_id]
      index [:user_id, :ip_region]
      index [:session_id]
      index [:created_at]
    end
  end

  actions do
    defaults [:read, :destroy]

    create :record do
      description "Records a sign-in attempt from where the action's context says it came from."
      accept [:user_id, :session_id, :status, :method, :device_id]

      change SetOrigin
      change CheckLoginOrigin
      change RecordPlatforms
    end

    update :verify do
      description "Finishes a sign-in that waited on a code, as the session it started."
      accept [:session_id]
      require_atomic? false

      change set_attribute(:status, :successful)

      change after_action(fn _changeset, login, _context ->
               with :ok <- Screening.check_ip_country(login.user_id, login.ip_region),
                    do: {:ok, login}
             end)

      change RecordPlatforms
    end

    update :untrust do
      description "Stops trusting where the account signed in from, so each asks for a code again."
      accept []
      change set_attribute(:status, :untrusted)
    end

    read :trusted do
      description """
      The account's successful sign-ins: from `ip_address`, or the `ip_region` if it names one,
      when either is given.
      """

      argument :user_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
      argument :ip_address, Flirtual.Types.Inet
      argument :ip_region, :string

      filter expr(user_id == ^arg(:user_id) and status == :successful)

      prepare fn query, _context ->
        ip_address = Ash.Query.get_argument(query, :ip_address)
        ip_region = Ash.Query.get_argument(query, :ip_region)

        cond do
          is_nil(ip_address) and is_nil(ip_region) ->
            query

          ip_region in [nil, "Unknown", "Tor"] ->
            Ash.Query.filter(query, ip_address == ^ip_address)

          true ->
            Ash.Query.filter(query, ip_address == ^ip_address or ip_region == ^ip_region)
        end
      end
    end

    read :platforms do
      description "One successful sign-in for each platform the account used, most recent first."
      argument :user_id, Flirtual.AshLegacyShortUUID, allow_nil?: false

      filter expr(user_id == ^arg(:user_id) and status == :successful and not is_nil(platform))

      prepare build(
                distinct: [:platform],
                distinct_sort: [created_at: :desc],
                sort: [created_at: :desc, platform: :asc]
              )
    end

    read :locations do
      description """
      Where the account signed in from, one row for each place at `precision` (`:region` or
      `:country`), most recent first.
      """

      argument :user_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
      argument :precision, :atom, allow_nil?: false, constraints: [one_of: [:region, :country]]

      filter expr(
               user_id == ^arg(:user_id) and status == :successful and not is_nil(ip_region) and
                 ip_region != "Unknown"
             )

      prepare fn query, _context ->
        location =
          case Ash.Query.get_argument(query, :precision) do
            :region -> :ip_region
            :country -> :ip_country
          end

        query
        |> Ash.Query.load(location)
        |> Ash.Query.distinct(location)
        |> Ash.Query.distinct_sort(created_at: :desc)
        |> Ash.Query.sort(created_at: :desc)
      end
    end
  end

  policies do
    policy always() do
      description "the API itself, never on someone's behalf"
      authorize_if actor_absent()
    end
  end

  attributes do
    attribute :id, Flirtual.AshLegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      default: &Flirtual.LegacyShortUUID.generate/0

    attribute :status, Status, allow_nil?: false, default: :failed
    attribute :method, :string
    attribute :ip_address, Flirtual.Types.Inet
    # "<region>, <country>", a bare country, "Unknown" or "Tor".
    attribute :ip_region, :string
    attribute :device_id, :string
    attribute :platform, :string

    create_timestamp :created_at, type: :utc_datetime
  end

  relationships do
    belongs_to :user, User, attribute_type: Flirtual.AshLegacyShortUUID

    belongs_to :session, Session,
      attribute_type: :string,
      description: "The session it started."

    has_one :verification, Verification
  end

  calculations do
    calculate :ip_country, :string, expr(fragment("regexp_replace(?, '^.*, ', '')", ip_region))
  end
end
