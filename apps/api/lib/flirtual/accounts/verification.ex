defmodule Flirtual.Accounts.Verification do
  @moduledoc """
  The code a password sign-in from somewhere new waits on (`Flirtual.Accounts.Login`), emailed
  to the account. A code lasts 15 minutes; asking again replaces it.

  Only the API issues and reads these, never on someone's behalf, and nothing routes here.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Flirtual.Accounts.Login

  @lifetime_minutes 15
  @unlucky_codes ~w(000000 111111 222222 333333 444444 555555 666666 777777 888888 999999 123456 123123)

  postgres do
    table "verifications"
    repo Flirtual.Repo

    references do
      reference :login, on_delete: :delete
    end
  end

  actions do
    defaults [:read]

    create :issue do
      description """
      Emails a new code for the sign-in, replacing any it had; whether its password was leaked
      is kept from the first. Ten every twelve hours for each account.
      """

      accept [:login_id, :leaked_password]
      upsert? true
      upsert_fields [:code, :created_at]

      change set_attribute(:code, &__MODULE__.generate_code/0)
      change Flirtual.Accounts.Changes.SendSignInCode
    end

    read :current do
      description "The sign-in's code, while it lasts."
      get_by [:login_id]
      filter expr(created_at >= ago(@lifetime_minutes, :minute))
    end
  end

  policies do
    policy always() do
      description "the API itself, never on someone's behalf"
      authorize_if actor_absent()
    end
  end

  attributes do
    attribute :code, :string, allow_nil?: false, sensitive?: true

    attribute :leaked_password, :boolean,
      allow_nil?: false,
      default: false,
      description: "Whether the sign-in's password is a leaked one, for the session it starts."

    create_timestamp :created_at, type: :utc_datetime
  end

  relationships do
    belongs_to :login, Login,
      primary_key?: true,
      allow_nil?: false,
      attribute_type: Flirtual.AshLegacyShortUUID
  end

  @doc false
  def generate_code do
    code =
      :crypto.strong_rand_bytes(4)
      |> :binary.decode_unsigned()
      |> rem(1_000_000)
      |> Integer.to_string()
      |> String.pad_leading(6, "0")

    if code in @unlucky_codes, do: generate_code(), else: code
  end
end
