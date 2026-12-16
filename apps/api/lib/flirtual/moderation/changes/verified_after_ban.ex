defmodule Flirtual.Moderation.Changes.VerifiedAfterBan do
  @moduledoc """
  Lets `unban_age_verified` through only for an underage ban, and a passed age check of the
  same user started after it. Puts the check's method in the changeset's context, for the
  unban event.
  """
  use Ash.Resource.Change

  alias Flirtual.Moderation
  alias Flirtual.Moderation.AgeVerification

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.before_action(changeset, fn changeset ->
      user_id = changeset.data.id
      id = Ash.Changeset.get_argument(changeset, :age_verification_id)
      ban = Moderation.get_active_event!(user_id, :banned, authorize?: false)

      with %{reason_id: "underage", created_at: banned_at} <- ban,
           {:ok, %AgeVerification{user_id: ^user_id, status: :complete} = verification} <-
             Ash.get(AgeVerification, id, authorize?: false),
           true <- DateTime.after?(verification.created_at, banned_at) do
        Ash.Changeset.set_context(changeset, %{age_verification_method: verification.method})
      else
        _ ->
          Ash.Changeset.add_error(changeset,
            field: :age_verification_id,
            message: "doesn't lift this ban"
          )
      end
    end)
  end
end
