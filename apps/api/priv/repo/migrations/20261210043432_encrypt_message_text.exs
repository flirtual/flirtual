defmodule Flirtual.Repo.Migrations.EncryptMessageText do
  use Ecto.Migration

  import Ecto.Query

  alias Flirtual.Vault.Messages

  def up do
    execute "SET LOCAL lock_timeout = '5s'"

    alter table(:messages) do
      add :encrypted_text, :binary
    end

    flush()

    encrypt("messages", :text, Messages)

    alter table(:messages) do
      remove :text
      modify :encrypted_text, :binary, null: false
    end
  end

  defp encrypt(table, column, vault) do
    rows =
      from(row in table,
        where: not is_nil(field(row, ^column)) and is_nil(field(row, ^:"encrypted_#{column}")),
        limit: 1000,
        select: {row.id, field(row, ^column)}
      )
      |> repo().all()

    if rows != [] do
      {ids, values} =
        rows
        |> Enum.map(fn {id, plaintext} ->
          {id, plaintext |> :erlang.term_to_binary() |> vault.encrypt!() |> Base.encode64()}
        end)
        |> Enum.unzip()

      repo().query!(
        """
        UPDATE #{table} SET encrypted_#{column} = batch.value
        FROM unnest($1::uuid[], $2::bytea[]) AS batch(id, value)
        WHERE #{table}.id = batch.id
        """,
        [ids, values]
      )

      encrypt(table, column, vault)
    end
  end
end
