defmodule Flirtual.User.Passkey do
  use Flirtual.Schema

  alias Flirtual.User

  schema "user_passkeys" do
    belongs_to(:user, User)

    field(:credential_id, :binary)
    field(:aaguid, Ecto.UUID)

    timestamps(updated_at: false, inserted_at: :created_at)
  end

  def default_assoc(), do: []
end
