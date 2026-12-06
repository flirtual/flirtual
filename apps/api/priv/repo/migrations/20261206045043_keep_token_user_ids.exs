defmodule Flirtual.Repo.Migrations.KeepTokenUserIds do
  @moduledoc """
  Keeps the id of the user each token's subject names beside it, so a session can join its
  user; tokens stored before fill it in from their subject. A user's tokens go with them.
  """

  use Ecto.Migration

  def up do
    alter table(:tokens) do
      add :user_id,
          references(:users,
            column: :id,
            name: "tokens_user_id_fkey",
            type: :uuid,
            prefix: "public",
            on_delete: :delete_all
          )
    end

    create index(:tokens, [:user_id])

    flush()

    %{rows: rows} =
      repo().query!("select distinct subject from tokens where subject like 'user?%'")

    for [subject] <- rows, {:ok, id} <- [Flirtual.Accounts.Token.user_id(subject)] do
      {:ok, user_id} = Ecto.UUID.dump(Flirtual.LegacyShortUUID.decode!(id))

      repo().query!(
        "update tokens set user_id = $1 where subject = $2 and exists (select from users where id = $1)",
        [user_id, subject]
      )
    end
  end

  def down do
    drop_if_exists index(:tokens, [:user_id])

    drop constraint(:tokens, "tokens_user_id_fkey")

    alter table(:tokens) do
      remove :user_id
    end
  end
end
