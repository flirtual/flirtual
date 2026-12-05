defmodule Flirtual.Repo.Migrations.RemoveRareLanguages do
  use Ecto.Migration

  @removed ~w(ae cu ia ie pi sa syc vo)

  def up do
    repo().query!(
      """
      UPDATE profiles
      SET languages = ARRAY(SELECT l FROM unnest(languages) AS l WHERE l <> ALL($1::citext[]))
      WHERE languages && $1::citext[]
      """,
      [@removed]
    )

    repo().query!(
      "DELETE FROM profile_advanced_filters WHERE category = 'language' AND value = ANY($1)",
      [@removed]
    )
  end
end
