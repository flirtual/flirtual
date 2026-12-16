defmodule Flirtual.Media.Classification do
  @moduledoc """
  What the image classification service (`apps/image-classification`) says about an image, and
  what moderation does about it. The service answers DeepDanbooru tags and two perceptual
  hashes, of the image and its mirror; `decide/2` turns those, with what the database already
  holds, into the effects the `:classify` action performs.
  """
  use Flirtual.Logger, :image_classification

  import Bitwise

  # These tags are not indicative of Flirtual's content policies, nor are they an explicit list
  # of forbidden content. They are simply used to classify images for moderation purposes.
  # https://github.com/flirtual/deep-danbooru
  # https://danbooru.donmai.us/wiki_pages/tag_groups
  @questionable_threshold 0.8

  @flag_tags [
    {"ahegao", :nsfw},
    {"ass_focus", :nsfw},
    {"baby", :underage},
    {"bdsm", :nsfw},
    {"bondage", :nsfw},
    {"breast_focus", :nsfw},
    {"breast_tattoo", :nsfw},
    {"cameltoe", :nsfw},
    {"chat_log", :spam},
    {"child", :underage},
    {"comic", :spam},
    {"cum", :nsfw},
    {"diaper", :underage},
    {"fellatio_gesture", :nsfw},
    {"foot_focus", :nsfw},
    {"groping", :nsfw},
    {"guro", :violence},
    {"implied_fellatio", :nsfw},
    {"implied_fingering", :nsfw},
    {"implied_masturbation", :nsfw},
    {"implied_sex", :nsfw},
    {"licking_foot", :nsfw},
    {"lingerie", :nsfw},
    {"meme", :spam},
    {"nude", :nsfw},
    {"oral_invitation", :nsfw},
    {"pasties", :nsfw},
    {"peeing", :nsfw},
    {"penetration_gesture", :nsfw},
    {"phone_screen", :spam},
    {"presenting", :nsfw},
    {"pubic_tattoo", :nsfw},
    {"severed_head", :violence},
    {"severed_limb", :violence},
    {"sex_toy", :nsfw},
    {"sexually_suggestive", :nsfw},
    {"stab", :violence},
    {"straddling", :nsfw},
    {"swastika", :hate},
    {"teenage", :underage},
    {"text-only_page", :spam},
    {"text_focus", :spam},
    {"top-down_bottom-up", :nsfw},
    {"underwear", :nsfw},
    {"vore", :nsfw},
    {"wall_of_text", :spam},
    {"watermark", :spam},
    {"rating:explicit", :nsfw},
    {"rating:questionable", :nsfw}
  ]

  @flag_tag_names Enum.map(@flag_tags, &elem(&1, 0))

  @doc "Max Hamming distance (of 64 bits) at which an image counts as a duplicate."
  def duplicate_threshold, do: 4

  @doc "Max Hamming distance at which a moderator's image search counts an image as a match."
  def search_threshold, do: 6

  @doc "The first flag category the classifications hit, or `:safe`."
  def category(%{"deepDanbooru" => tags}) do
    Enum.find_value(@flag_tags, :safe, fn {tag, category} ->
      case Map.fetch(tags, tag) do
        {:ok, v} when tag != "rating:questionable" or v > @questionable_threshold -> category
        _ -> false
      end
    end)
  end

  def category(_), do: :safe

  @doc "The classifications' tags that can flag an image, with their scores."
  def flagged_tags(%{"deepDanbooru" => tags}), do: Map.take(tags, @flag_tag_names)
  def flagged_tags(_), do: %{}

  @uint64_max 0x1_0000_0000_0000_0000
  @int64_max 0x8000_0000_0000_0000

  @doc "A 64-character binary perceptual hash as a signed 64-bit integer, or nil if malformed."
  def hash_to_integer(hash) when is_binary(hash) do
    if hash =~ ~r/^[01]{64}$/ do
      case String.to_integer(hash, 2) do
        value when value >= @int64_max -> value - @uint64_max
        value -> value
      end
    end
  end

  def hash_to_integer(_), do: nil

  @doc "The Hamming distance between two 64-bit hashes held as signed integers."
  def distance(a, b) do
    bits = a |> bxor(b) |> band(0xFFFFFFFFFFFFFFFF)
    for <<(bit::1 <- <<bits::64>>)>>, reduce: 0, do: (acc -> acc + bit)
  end

  @doc "The closest distance between a hash and any of the query hashes."
  def min_distance(query_hashes, hash),
    do: query_hashes |> Enum.map(&distance(&1, hash)) |> Enum.min()

  @doc """
  What to do with a classified image, as data:

  - `{:remove_reupload, removal, distance}` when it matches an image moderators removed from
    the same profile, or quarantined from any; nothing else happens to it.
  - otherwise, `{:set_hash, hash}`, then `{:flag, category}` when a tag flags it and
    `{:duplicate, matches, distance}` when another profile has a close image, each unless an
    identical flag still stands (`facts.repeated`).

  `facts` holds the database's side: `removals` (`{event, distance}` within the threshold),
  `matches` (other profiles' images within it) and `repeated` (flag types already standing).
  """
  def decide(%{classifications: classifications, hash: hash}, facts) do
    case closest_removal(facts.removals) do
      {removal, distance} ->
        [{:remove_reupload, removal, distance}]

      nil ->
        category = category(classifications)

        Enum.reject(
          [
            is_integer(hash) && {:set_hash, hash},
            (category != :safe and :flagged_image not in facts.repeated) && {:flag, category},
            (facts.matches != [] and :flagged_duplicate_image not in facts.repeated) &&
              {:duplicate, facts.matches, facts.match_distance}
          ],
          &(&1 == false)
        )
    end
  end

  # A quarantine outranks a removal, then the closest wins.
  defp closest_removal(removals),
    do:
      Enum.min_by(
        removals,
        fn {event, distance} -> {event.type != :image_quarantined, distance} end,
        fn -> nil end
      )

  @doc """
  Sends an image to the classification service: its classifications and both hashes, as
  integers. Fails when the service is down, so the job retries.
  """
  def classify(url) when is_binary(url) do
    with {:ok, origin, token} <- service() do
      case Req.request(
             method: :post,
             url: origin <> "/classify",
             json: %{url: url},
             headers: [{"authorization", "Bearer " <> token}],
             receive_timeout: 60_000,
             retry: false,
             finch: [name: Flirtual.FinchInternal]
           ) do
        {:ok, %Req.Response{status: 200, body: %{"classifications" => classifications} = body}} ->
          {:ok,
           %{
             classifications: classifications,
             hash: hash_to_integer(body["hash"]),
             flipped: hash_to_integer(body["flipped"])
           }}

        {:ok, %Req.Response{status: status}} ->
          {:error, {:classify_failed, status}}

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  @doc "Both perceptual hashes of an image's bytes, as integers."
  def hash(bytes) when is_binary(bytes) do
    with {:ok, origin, token} <- service(),
         {:ok, %Req.Response{status: 200, body: body}} <-
           Req.request(
             method: :post,
             url: origin <> "/hash",
             body: bytes,
             headers: [
               {"authorization", "Bearer " <> token},
               {"content-type", "application/octet-stream"}
             ],
             receive_timeout: 15_000,
             decode_body: false,
             retry: false,
             finch: [name: Flirtual.FinchInternal]
           ),
         {:ok, %{"hash" => hash} = hashes} when is_binary(hash) <- Jason.decode(body) do
      {:ok,
       Enum.filter([hash_to_integer(hash), hash_to_integer(hashes["flipped"])], &is_integer/1)}
    else
      reason ->
        log(:error, ["hash"], reason)
        {:error, :hash_failed}
    end
  end

  @doc "Whether the classification service is configured; without it, nothing is classified."
  def enabled?, do: match?({:ok, _, _}, service())

  defp service do
    with origin when is_binary(origin) <-
           Application.get_env(:flirtual, :image_classification_origin),
         token when is_binary(token) <- Application.get_env(:flirtual, :image_access_token) do
      {:ok, origin, token}
    else
      _ -> {:error, :not_configured}
    end
  end
end
