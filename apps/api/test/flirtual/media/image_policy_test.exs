defmodule Flirtual.Media.ImagePolicyTest do
  # Who may do what with an image: viewer × image → the literal answer.
  use ExUnit.Case, async: false

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Billing.Entitlement
  alias Flirtual.Media.{Image, Pipeline}
  alias Flirtual.Repo

  import Flirtual.Test.Media

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    owner = user("owner")
    other = user("other")
    moderator = user("moderator", [:moderator])

    %{
      owner: owner,
      other: other,
      moderator: moderator,
      processed: image(profile_id: owner.id, author_id: "usr_author"),
      unprocessed: image(profile_id: owner.id, external_id: nil, order: 1)
    }
  end

  defp viewers(context), do: Map.take(context, [:owner, :other, :moderator])

  defp read(image, actor) do
    case Ash.get(Image, image.id, actor: actor, not_found_error?: false) do
      {:ok, %Image{}} -> :visible
      {:ok, nil} -> :hidden
    end
  end

  # Catches: an unprocessed upload (not yet checked by anyone) shown to other users.
  test "an unprocessed image is only visible to its owner and moderators", context do
    assert Map.new(viewers(context), fn {name, actor} -> {name, read(context.unprocessed, actor)} end) ==
             %{owner: :visible, other: :hidden, moderator: :visible}

    assert read(context.unprocessed, nil) == :hidden
  end

  # Catches: processed images hidden from profile viewers.
  test "a processed image is visible to everyone signed in", context do
    assert Map.new(viewers(context), fn {name, actor} -> {name, read(context.processed, actor)} end) ==
             %{owner: :visible, other: :visible, moderator: :visible}
  end

  # Catches: the upload's original URL, which skips processing, or the VRChat author, which is
  # for moderators, sent to anyone else.
  test "the original file goes to the owner and moderators, the author to moderators", context do
    fields =
      Map.new(viewers(context), fn {name, actor} ->
        image = Ash.get!(Image, context.processed.id, actor: actor)
        {name, {is_binary(image.original_file), is_binary(image.author_id)}}
      end)

    assert fields == %{owner: {true, false}, other: {false, false}, moderator: {true, true}}
  end

  defp can(action, image, actor), do: Ash.can?({image, action}, actor)

  # Catches: anyone deleting someone else's picture, a moderator's removal going unrecorded as a
  # plain delete, or moderators losing the ability to remove one.
  test "an owner deletes their image, and only a moderator removes someone else's", context do
    assert Map.new(viewers(context), fn {name, actor} ->
             {name, {can(:destroy, context.processed, actor), can(:remove, context.processed, actor)}}
           end) == %{owner: {true, false}, other: {false, false}, moderator: {false, true}}
  end

  # Catches: a moderator's own image recorded as a removal from their own profile.
  test "a moderator deletes their own image, rather than removing it", context do
    own = image(profile_id: context.moderator.id)

    assert {can(:destroy, own, context.moderator), can(:remove, own, context.moderator)} ==
             {true, false}
  end

  # Catches: an owner quarantining (and so reporting) their own image, or a non-moderator any.
  test "only moderators quarantine an image", context do
    assert Map.new(viewers(context), fn {name, actor} ->
             {name, can(:quarantine, context.processed, actor)}
           end) == %{owner: false, other: false, moderator: true}
  end

  # Catches: the worker's callback open to the public or to signed-in users, who could then
  # point any upload at variants of their choosing.
  test "only the image pipeline records variants", context do
    actors = Map.put(viewers(context), :pipeline, %Pipeline{})

    assert Map.new(actors, fn {name, actor} -> {name, Ash.can?({Image, :record_variants}, actor)} end) ==
             %{owner: false, other: false, moderator: false, pipeline: true}

    refute Ash.can?({Image, :record_variants}, nil)
  end

  # Catches: the pipeline's token, or no session, minting upload tokens or editing a profile.
  test "uploads and profile images are for signed-in users", context do
    for action <- [:create_upload, :set_profile_images] do
      assert {action, Ash.can?({Image, action}, context.other), Ash.can?({Image, action}, %Pipeline{}),
              Ash.can?({Image, action}, nil)} == {action, true, false, false}
    end
  end

  # Catches: reverse image search, which reveals who else uses a picture, open to users.
  test "only moderators search images by hash", context do
    for action <- [:similar, :search] do
      assert {action,
              Map.new(viewers(context), fn {name, actor} -> {name, Ash.can?({Image, action}, actor)} end)} ==
               {action, %{owner: false, other: false, moderator: true}}
    end
  end

  # Catches: browsing a world's photos without Premium, or without a photo of your own there.
  test "a world's images are for moderators, and subscribers with an image in it", context do
    image(profile_id: context.owner.id, world_id: "wrld_shared", order: 2)
    premium = [%Entitlement{plan_id: "lifetime", kind: :one_time}]

    can_browse = fn actor ->
      Image
      |> Ash.Query.for_read(:in_world, %{world_id: "wrld_shared"}, actor: actor)
      |> Ash.can?(actor)
    end

    assert {
             can_browse.(context.moderator),
             can_browse.(context.owner),
             can_browse.(%{context.owner | entitlements: premium}),
             can_browse.(%{context.other | entitlements: premium})
           } == {true, false, true, false}
  end
end
