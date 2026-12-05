defmodule Flirtual.Repo do
  use AshPostgres.Repo,
    otp_app: :flirtual

  @doc """
  Name of the dedicated pool Oban uses for queries outside a transaction, so its
  volume doesn't contend with the pool serving web requests. Started in prod
  only; Oban keeps using the default pool inside app transactions.
  """
  def oban_repo, do: __MODULE__.Oban
  @impl true
  def installed_extensions do
    # Add extensions here, and the migration generator will install them.
    ["ash-functions", "citext", "pg_trgm"]
  end

  # Don't open unnecessary transactions
  # will default to `false` in 4.0
  @impl true
  def prefer_transaction? do
    false
  end

  @impl true
  def min_pg_version do
    %Version{major: 16, minor: 0, patch: 0}
  end
end
