defmodule Flirtual.Billing.Premium do
  @moduledoc """
  What starting and ending Premium changes outside billing: today's matchmaking limits, and the
  Premium-only profile settings. They write other areas' tables, in the caller's transaction.
  """
  import Ecto.Query

  alias Flirtual.{Profiles, Repo, Users}
  alias Flirtual.User.Profile.Queue

  @default_weights %{
    monopoly: 1.0,
    games: 1.0,
    default_interests: 1.0,
    custom_interests: 1.0,
    personality: 1.0,
    relationships: 1.0,
    domsub: 1.0,
    kinks: 1.0,
    languages: 1.0,
    likes: 1.0
  }

  @doc "Lifts today's like and pass limits."
  def started(user_id) do
    {_, nil} =
      Queue
      |> where(profile_id: ^user_id)
      |> Repo.update_all(set: [likes_count: 0, passes_count: 0, reset_at: nil])

    :ok
  end

  @doc "Puts custom weights and profile colours back to their defaults."
  def ended(user_id) do
    profile = Users.get(user_id).profile

    with {:ok, _} <- reset_weights(profile.custom_weights),
         {:ok, _} <-
           user_id
           |> Profiles.get_profile!(authorize?: false)
           |> Profiles.reset_colors(authorize?: false) do
      :ok
    end
  end

  defp reset_weights(nil), do: {:ok, nil}

  defp reset_weights(custom_weights),
    do: custom_weights |> Ecto.Changeset.change(@default_weights) |> Repo.update()
end
