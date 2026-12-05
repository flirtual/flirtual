defmodule Flirtual.Connection do
  @moduledoc """
  The Ecto view of `connections` that login, flags and search still read, and the shape the
  session and user JSON send. Writes go through `Flirtual.Connections`.
  """
  use Flirtual.Schema

  import Ecto.Query

  require Flirtual.Utilities
  import Flirtual.Utilities

  alias Flirtual.Connection
  alias Flirtual.Connections.{Providers, Type}
  alias Flirtual.Repo
  alias Flirtual.User

  schema "connections" do
    belongs_to(:user, User)

    field(:type, Ecto.Enum, values: Type.values())
    field(:uid, :string)

    field(:display_name, :string)
    field(:avatar, :string)

    field(:scope, {:array, :string})

    timestamps()
  end

  def default_assoc(), do: []

  def get(uid: uid, type: type) do
    Connection
    |> where(uid: ^uid, type: ^type)
    |> preload(user: ^User.default_assoc())
    |> Repo.one()
  end

  def get(user_id, type) when is_uid(user_id) do
    Connection
    |> where(user_id: ^user_id, type: ^type)
    |> Repo.one()
  end

  defimpl Jason.Encoder do
    def encode(connection, options) do
      provider = Providers.module!(connection.type)

      %{
        id: connection.id,
        uid: connection.uid,
        type: connection.type,
        display_name: connection.display_name,
        avatar_url: provider.profile_avatar_url(connection),
        url: provider.profile_url(connection),
        updated_at: connection.updated_at
      }
      |> Map.reject(fn {_key, value} -> is_nil(value) end)
      |> Jason.Encode.map(options)
    end
  end
end
