defmodule Flirtual.Repo.Migrations.PointSessionIdsAtTokens do
  @moduledoc """
  A session is now a token, named by its `jti`. Logins forget the old sessions they opened
  (nothing reads them), and transfers, which live a minute, start over.
  """
  use Ecto.Migration

  def up do
    execute "delete from session_transfers"

    alter table(:session_transfers) do
      remove :session_id

      add :session_id, references(:tokens, column: :jti, type: :text, on_delete: :delete_all),
        null: false
    end

    alter table(:logins) do
      remove :session_id
      add :session_id, references(:tokens, column: :jti, type: :text, on_delete: :nilify_all)
    end

    create index(:logins, [:session_id])
  end
end
