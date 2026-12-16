defmodule Flirtual.Moderation.AgeVerification.BanUnderage do
  @moduledoc """
  Bans the actor as underage when the age range their platform reported tops out under 18,
  unless they already passed an age check.
  """
  use Ash.Resource.Change

  alias Flirtual.Moderation
  alias Flirtual.Moderation.AgeVerification

  @impl true
  def change(changeset, _options, context) do
    Ash.Changeset.after_action(changeset, fn _changeset, verification ->
      if underage?(verification) and not AgeVerification.passed?(verification.user_id) do
        source = %{
          source: "age_range",
          age_range:
            Map.take(verification, [:provider, :declaration, :age_lower, :age_upper, :region])
        }

        standing = Ash.get!(Flirtual.Moderation.Standing, verification.user_id, authorize?: false)

        case Moderation.ban_underage(standing, source, actor: context.actor) do
          {:ok, _} -> {:ok, verification}
          {:error, %Ash.Error.Invalid{}} -> {:ok, verification}
          error -> error
        end
      else
        {:ok, verification}
      end
    end)
  end

  defp underage?(%{age_upper: age_upper}),
    do: is_integer(age_upper) and age_upper < AgeVerification.threshold()
end
