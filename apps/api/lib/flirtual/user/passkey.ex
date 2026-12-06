defmodule Flirtual.User.Passkey do
  use Flirtual.Schema
  use Flirtual.Policy.Target, policy: Flirtual.User.Passkey.Policy

  alias Flirtual.User
  alias Flirtual.User.Passkey

  schema "user_passkeys" do
    belongs_to(:user, User)

    field(:credential_id, :binary)
    field(:aaguid, Ecto.UUID)

    timestamps(updated_at: false, inserted_at: :created_at)
  end

  def default_assoc(), do: []

  defimpl Jason.Encoder do
    use Flirtual.Encoder,
      only: [
        :id,
        :aaguid,
        :created_at
      ]
  end
end

defmodule Flirtual.User.Passkey.Policy do
  use Flirtual.Policy

  alias Flirtual.User.Passkey

  def authorize(
        :read,
        %Plug.Conn{
          assigns: %{
            session: %{
              user_id: user_id
            }
          }
        },
        %Passkey{
          user_id: user_id
        }
      ) do
    true
  end

  def authorize(_, _, _), do: false

  @own_property_keys [
    :aaguid,
    :created_at
  ]

  def transform(
        key,
        %Plug.Conn{
          assigns: %{
            session: %{
              user_id: user_id
            }
          }
        },
        %Passkey{
          user_id: user_id
        } = passkey
      )
      when key in @own_property_keys,
      do: passkey[key]

  def transform(key, _, _) when key in @own_property_keys, do: nil
end
