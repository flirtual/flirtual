defmodule Flirtual.Search.Document do
  @moduledoc """
  A user's `Flirtual.Search.Profile` document: built from their profile, written when they
  change, removed once they're no longer visible.
  """

  import Bitwise
  import Flirtual.Utilities

  require Ash.Query

  alias Flirtual.Accounts.User
  alias Flirtual.Data.{Kink, Sexuality}
  alias Flirtual.{Features, Matchmaking}
  alias Flirtual.Profiles.Tags
  alias Flirtual.Search.{Profile, Tokens}

  # Far-away sentinel so candidates without a value never receive closeness
  # boosts (a missing trait would otherwise score as a perfect match).
  @personality_missing 99

  # Timezone sentinel: the tz factor is zeroed at or above this, so a missing
  # timezone never earns a proximity boost.
  @tz_missing 999

  @reindex_batch_size 250

  @doc "What `encode/1` reads of the user, to load on an `Accounts.User`."
  def load, do: [preferences: :privacy, profile: :preferences]

  @doc "Indexes each visible user and removes the rest."
  def sync(user_ids) when is_list(user_ids) do
    users =
      User
      |> Ash.Query.filter(id in ^user_ids)
      |> Ash.Query.load(load())
      |> Ash.read!(authorize?: false)

    {visible, hidden} = Enum.split_with(users, &(&1.status == :visible))
    gone = user_ids -- Enum.map(users, & &1.id)

    with :ok <- index(visible), do: remove(Enum.map(hidden, & &1.id) ++ gone)
  end

  defp index([]), do: :ok

  defp index(users) do
    users
    |> Enum.map(&row/1)
    |> Ash.bulk_create(Profile, :index, return_errors?: true, stop_on_error?: true)
    |> case do
      %Ash.BulkResult{status: :success} -> :ok
      %Ash.BulkResult{errors: errors} -> {:error, errors}
    end
  end

  @doc "Removes users' documents, if they have one."
  def remove([]), do: :ok

  def remove(user_ids) do
    Profile
    |> Ash.Query.filter(id in ^Enum.map(user_ids, &hash/1))
    |> Ash.bulk_destroy(:destroy, %{}, strategy: :stream, return_errors?: true)
    |> case do
      %Ash.BulkResult{status: :success} -> :ok
      %Ash.BulkResult{errors: errors} -> {:error, errors}
    end
  end

  @doc "Creates the index if it's missing, then reindexes every user if it holds nobody."
  def reindex_if_empty do
    :ok = AshManticore.DataLayer.create_table(Profile)

    case Profile |> Ash.Query.limit(1) |> Ash.read() do
      {:ok, []} -> reindex_all()
      {:ok, _} -> :ok
      {:error, error} -> {:error, error}
    end
  end

  defp reindex_all do
    User
    |> Ash.Query.select([:id])
    |> Ash.read!(authorize?: false)
    |> Enum.map(& &1.id)
    |> Enum.chunk_every(@reindex_batch_size)
    |> Enum.reduce_while(:ok, fn user_ids, :ok ->
      case sync(user_ids) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  @doc "Reweighs a user's likes in their document, if they have one."
  def refresh_like_multiplier(user_id) do
    case Ash.get(Profile, hash(user_id), error?: false) do
      {:ok, nil} ->
        :ok

      {:ok, document} ->
        with {:ok, _} <-
               Ash.update(document, %{like_multiplier: Matchmaking.like_multiplier(user_id)},
                 action: :reweigh
               ),
             do: :ok

      {:error, error} ->
        {:error, error}
    end
  end

  @doc """
  A 63-bit hash of a string, as ids, tags and tokens are stored. Never 0, Manticore's missing
  document id; mapping a rare zero to one keeps every field collision-equivalent.
  """
  def hash(term) do
    <<n::unsigned-integer-size(64), _::binary>> = :crypto.hash(:sha256, to_string(term))
    max(n &&& 0x7FFFFFFFFFFFFFFF, 1)
  end

  def unix(nil), do: 0
  def unix(%DateTime{} = datetime), do: DateTime.to_unix(datetime)

  def unix(%Date{} = date),
    do: date |> DateTime.new!(~T[00:00:00], "Etc/UTC") |> DateTime.to_unix()

  def unix(%NaiveDateTime{} = naive),
    do: naive |> DateTime.from_naive!("Etc/UTC") |> DateTime.to_unix()

  def personality_missing, do: @personality_missing
  def tz_missing, do: @tz_missing

  @doc "The document of a visible user, as `Flirtual.Search.Profile` stores it."
  def row(%User{} = user) do
    document = encode(user)

    {has_geo, lat, lon} =
      case document.geolocation do
        {lat, lon} -> {true, lat, lon}
        nil -> {false, 0.0, 0.0}
      end

    %{
      id: hash(user.id),
      uid: user.id,
      dob: unix(document.dob),
      active_at: unix(document.active_at),
      agemin: document.agemin,
      agemax: document.agemax,
      openness: document.openness,
      conscientiousness: document.conscientiousness,
      agreeableness: document.agreeableness,
      tags: Enum.map(document.tags, &hash/1),
      tags_lf: Enum.map(document.tags_lf, &hash/1),
      country: (document.country && hash(document.country)) || 0,
      languages: Enum.map(document.languages, &hash/1),
      boosts: Enum.map(document.boosts, &hash/1),
      nsfw: document.nsfw,
      hidden_from_nonvisible: document.hidden_from_nonvisible,
      tz_norm: document.tz_norm || @tz_missing,
      has_geo: has_geo,
      lat: lat * 1.0,
      lon: lon * 1.0,
      like_multiplier: Matchmaking.like_multiplier(user.id)
    }
  end

  @doc "The document's fields before hashing, readable, for debugging."
  def encode(%User{} = user) do
    profile = user.profile
    nsfw = user.preferences.nsfw
    privacy = user.preferences.privacy

    profile_tags = Tags.all(profile)

    tags =
      (profile_tags ++ Tags.normalize_aliases(profile_tags))
      |> Enum.uniq()
      |> then(&if(nsfw, do: &1, else: reject_kinks(&1)))

    tags_lf =
      (profile.preferences.genders ++ profile.preferences.kinks)
      |> then(
        &if(nsfw,
          do: &1 ++ Tags.normalize_pairs(profile.kinks),
          else: reject_kinks(&1)
        )
      )

    %{
      id: user.id,
      dob: user.born_at,
      active_at: user.exact_active_at,
      agemin: profile.preferences.agemin || 18,
      agemax: profile.preferences.agemax || 128,
      openness: profile.openness_score || @personality_missing,
      conscientiousness: profile.conscientiousness_score || @personality_missing,
      agreeableness: profile.agreeableness_score || @personality_missing,
      # Tags whose privacy isn't "everyone" are dropped from the filterable
      # fields, so advanced filters can't include or exclude by them. They stay
      # in `boosts` for scoring.
      tags: filterable_tag_ids(tags, privacy),
      tags_lf: tags_lf |> Enum.map(&Tokens.entry/1) |> Enum.uniq() |> Enum.sort(),
      country: if(not private?(privacy, :country), do: profile.country),
      languages: Enum.map(profile.languages, & &1.id),
      nsfw: nsfw,
      hidden_from_nonvisible:
        user.tns_discord_in_biography !== nil and :moderator not in user.tags and
          :admin not in user.tags,
      tz_norm: profile.stored_timezone && timezone_normalized(profile.stored_timezone),
      geolocation:
        if(profile.latitude && profile.longitude,
          do: {profile.latitude, profile.longitude},
          else: nil
        ),
      boosts: boosts(user, tags, Enum.uniq(tags_lf), privacy)
    }
  end

  defp reject_kinks(tags), do: Enum.reject(tags, &match?(%Kink{}, &1))

  # Whether a privacy-gated category is hidden from "everyone" (matches/me).
  defp private?(nil, _category), do: false
  defp private?(privacy, category), do: Map.get(privacy, category) != :everyone

  defp filterable_tag_ids(tags, privacy) do
    tags
    |> then(
      &if(private?(privacy, :sexuality),
        do: Enum.reject(&1, fn tag -> match?(%Sexuality{}, tag) end),
        else: &1
      )
    )
    |> then(&if(private?(privacy, :kinks), do: reject_kinks(&1), else: &1))
    |> Enum.map(&Tokens.entry/1)
    |> Enum.sort()
  end

  defp boosts(%User{} = user, tags, tags_lf, privacy) do
    profile = user.profile
    nsfw = user.preferences.nsfw

    [
      Enum.map(tags, &Tokens.tag/1),
      Enum.map(tags_lf, &Tokens.tag_lf/1),
      Enum.map(profile.custom_interests || [], &Tokens.custom_interest/1),
      Enum.map(profile.languages, &Tokens.language(&1.id)),
      Enum.map(profile.relationship_types, &Tokens.relationship(&1.id)),
      if(profile.monopoly, do: [Tokens.monopoly(profile.monopoly)], else: []),
      if(nsfw && profile.domsub, do: [Tokens.domsub(profile.domsub)], else: []),
      if(nsfw && profile.domsub && not private?(privacy, :kinks),
        do: [Tokens.public_domsub(profile.domsub)],
        else: []
      ),
      if(profile.country, do: [Tokens.country(profile.country)], else: []),
      # Personality poles are only filter tokens; hide them when private
      # (personality scoring factor reads the numeric traits, not these).
      personality_boosts(profile, privacy)
    ]
    |> List.flatten()
    |> Enum.uniq()
  end

  defp personality_boosts(profile, privacy) do
    if private?(privacy, :personality) or not Features.personality?(),
      do: [],
      else: personality_tokens(profile)
  end

  # Big Five poles, so profiles can be filtered by personality trait.
  @personality_poles %{
    openness_score: {"openminded", "practical"},
    conscientiousness_score: {"reliable", "freespirited"},
    agreeableness_score: {"friendly", "straightforward"}
  }

  defp personality_tokens(profile) do
    Enum.flat_map(@personality_poles, fn {trait, {positive, negative}} ->
      case Map.get(profile, trait) do
        value when is_integer(value) and value > 0 -> [Tokens.personality(positive)]
        value when is_integer(value) and value < 0 -> [Tokens.personality(negative)]
        _ -> []
      end
    end)
  end
end
