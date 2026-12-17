defmodule Flirtual.Media.ImageActionsTest do
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  require Ash.Query
  import Flirtual.Test.Media

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Media.{Image, Pipeline}
  alias Flirtual.Moderation.Event
  alias Flirtual.ObanWorkers.DeleteImageObjects
  alias Flirtual.Repo

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    %{owner: user("owner"), other: user("other"), moderator: user("moderator", [:moderator])}
  end

  defp set_images(actor, images) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      Image
      |> Ash.ActionInput.for_action(:set_profile_images, %{profile_id: actor.id, images: images},
        actor: actor
      )
      |> Ash.run_action()
    end)
  end

  defp record_variants(original_file) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      Image
      |> Ash.Changeset.for_create(
        :record_variants,
        %{
          original_file: original_file,
          external_id: Ecto.UUID.generate(),
          blur_id: Ecto.UUID.generate()
        },
        actor: %Pipeline{}
      )
      |> Ash.create()
    end)
  end

  defp profile_images(user) do
    Image
    |> Ash.Query.filter(profile_id == ^user.id)
    |> Ash.read!(authorize?: false)
    |> Enum.sort_by(& &1.order)
    |> Enum.map(&{&1.original_file, &1.order})
  end

  defp events_of(user_id) do
    Event
    |> Ash.Query.filter(user_id == ^user_id)
    |> Ash.read!(authorize?: false)
  end

  describe "set_profile_images" do
    # Catches: the order sent ignored, an image left out kept on the profile, or a stale id
    # (deleted on another device) failing the whole save.
    test "attaches uploads, keeps and reorders ids, and deletes the rest", %{owner: owner} do
      kept =
        image(
          profile_id: owner.id,
          original_file: "00000000-0000-0000-0000-00000000000a",
          order: 0
        )

      dropped =
        image(
          profile_id: owner.id,
          original_file: "00000000-0000-0000-0000-00000000000b",
          order: 1
        )

      upload = "00000000-0000-0000-0000-00000000000c"
      stale = Flirtual.LegacyShortUUID.generate()

      assert {:ok, _} =
               set_images(owner, [%{original_file: upload}, %{id: stale}, %{id: kept.id}])

      assert profile_images(owner) == [
               {"00000000-0000-0000-0000-00000000000c", 0},
               {"00000000-0000-0000-0000-00000000000a", 1}
             ]

      assert [%{args: %{"objects" => objects}}] = all_enqueued(worker: DeleteImageObjects)
      assert Enum.any?(objects, &match?([_, "00000000-0000-0000-0000-00000000000b"], &1))
      assert Ash.get(Image, dropped.id, authorize?: false, not_found_error?: false) == {:ok, nil}
    end

    # Catches: an attach that loses the race against processing creating a second row, or
    # dropping the variants processing already recorded.
    test "adopts the row processing made for an upload", %{owner: owner} do
      upload = Ecto.UUID.generate()
      {:ok, processed} = record_variants(upload)

      assert {:ok, [attached]} = set_images(owner, [%{original_file: upload}])

      assert {attached.id, attached.external_id, attached.profile_id} ==
               {processed.id, processed.external_id, owner.id}
    end

    # Catches: variants reported after attaching not reaching the attached row.
    test "variants reported later land on the attached row", %{owner: owner} do
      upload = Ecto.UUID.generate()
      {:ok, [attached]} = set_images(owner, [%{original_file: upload}])
      {:ok, _} = record_variants(upload)

      assert %Image{external_id: external_id, profile_id: profile_id} =
               Ash.get!(Image, attached.id, authorize?: false)

      assert {is_binary(external_id), profile_id} == {true, owner.id}
    end

    # Catches: attaching someone else's upload key, which would move their picture.
    test "refuses an upload on another profile", %{owner: owner, other: other} do
      theirs = image(profile_id: other.id)

      assert {:error, %Ash.Error.Forbidden{errors: [%Flirtual.Media.Errors.ImageUnavailable{}]}} =
               set_images(owner, [%{original_file: theirs.original_file}])

      assert Ash.get!(Image, theirs.id, authorize?: false).profile_id == other.id
    end

    # Catches: a banned user's retained hash row reattached or overwritten, losing the
    # record moderation keeps of it.
    test "leaves a retained hash row alone", %{owner: owner} do
      retained = image(profile_id: nil, suspended_url: "https://discord.test/ban", hash: 1)

      assert {:error, _} = set_images(owner, [%{original_file: retained.original_file}])
      assert {:error, _} = record_variants(retained.original_file)

      assert %Image{profile_id: nil, external_id: external_id} =
               Ash.get!(Image, retained.id, authorize?: false)

      assert external_id == retained.external_id
    end

    # Catches: an item naming both or neither of an id and an upload accepted.
    test "refuses an item without exactly one of id and original_file", %{owner: owner} do
      assert {:error, %Ash.Error.Invalid{}} = set_images(owner, [%{}])
    end
  end

  describe "destroy" do
    # Catches: a moderator's removal leaving no record, so a re-upload isn't caught.
    test "a moderator deleting someone's image records it, with its hash", context do
      removed = image(profile_id: context.owner.id, hash: 42)

      Oban.Testing.with_testing_mode(:manual, fn ->
        assert :ok = Ash.destroy(removed, actor: context.moderator)
      end)

      assert [%Event{type: :image_removed, details: %{"hash" => 42}}] =
               events_of(context.owner.id)
    end

    # Catches: an owner deleting their own picture logged as a moderator removal.
    test "an owner deleting their own image records nothing", %{owner: owner} do
      mine = image(profile_id: owner.id, hash: 42)

      Oban.Testing.with_testing_mode(:manual, fn ->
        assert :ok = Ash.destroy(mine, actor: owner)
      end)

      assert events_of(owner.id) == []
    end

    # Catches: quarantine deleting the image without the legally required record.
    test "quarantine records the image with its hash", context do
      illegal = image(profile_id: context.owner.id, hash: 7)

      Oban.Testing.with_testing_mode(:manual, fn ->
        assert :ok = Ash.destroy(illegal, action: :quarantine, actor: context.moderator)
      end)

      assert [%Event{type: :image_quarantined, details: %{"hash" => 7}}] =
               events_of(context.owner.id)
    end
  end

  # Catches: the SQL distance counting bits wrong, the source image matched to itself, or
  # matches unsorted.
  test "similar finds images within six bits, closest first, without the source", context do
    source = image(profile_id: context.owner.id, hash: 0b1111)
    close = image(profile_id: context.other.id, hash: 0b1110)
    closer = image(profile_id: context.other.id, hash: 0b1111, order: 1)
    _far = image(profile_id: context.other.id, hash: 0b1111_1111_1111, order: 2)
    _detached = image(profile_id: nil, hash: 0b1111, suspended_url: "https://discord.test/ban")

    ids =
      Image
      |> Ash.Query.for_read(:similar, %{image_id: source.id}, actor: context.moderator)
      |> Ash.read!()
      |> Enum.map(& &1.id)

    assert ids == [closer.id, close.id]
  end

  # Catches: the upload limit not enforced, letting one account fill the bucket.
  test "a user gets 100 uploads in twelve hours", %{owner: owner} do
    create = fn ->
      Image |> Ash.ActionInput.for_action(:create_upload, %{}, actor: owner) |> Ash.run_action()
    end

    assert Enum.all?(1..100, fn _ -> match?({:ok, %{id: _, upload_token: _}}, create.()) end)
    assert {:error, %Ash.Error.Forbidden{errors: [%AshRateLimiter.LimitExceeded{}]}} = create.()
  end

  # Catches: the profile in the path ignored, so an image is deleted from under any profile's
  # path, or never deleted from its own.
  test "an image is deleted only under its own profile's path", %{owner: owner, other: other} do
    mine = image(profile_id: owner.id)
    token = Flirtual.Test.Accounts.session!(owner).token

    delete_image = fn profile_id ->
      conn =
        :delete
        |> Plug.Test.conn("/v2/profiles/#{profile_id}/images/#{mine.id}")
        |> Plug.Test.init_test_session(user_token: token)

      Oban.Testing.with_testing_mode(:manual, fn -> FlirtualWeb.Endpoint.call(conn, []) end).status
    end

    assert {delete_image.(other.id), delete_image.(owner.id)} == {404, 204}
    assert Ash.get(Image, mine.id, authorize?: false, not_found_error?: false) == {:ok, nil}
  end

  describe "the pipeline's REST boundary" do
    import Plug.Test

    defp post_variants(authorization, original_file) do
      conn =
        conn(
          :post,
          "/v2/media/variants",
          Jason.encode!(%{
            original_file: original_file,
            external_id: Ecto.UUID.generate(),
            blur_id: Ecto.UUID.generate()
          })
        )
        |> Plug.Conn.put_req_header("content-type", "application/json")
        |> then(
          &if authorization,
            do: Plug.Conn.put_req_header(&1, "authorization", authorization),
            else: &1
        )

      Oban.Testing.with_testing_mode(:manual, fn -> FlirtualWeb.Endpoint.call(conn, []) end).status
    end

    # Catches: the variants callback reachable without the image access token, or refusing it.
    test "variants need the image access token" do
      token = Application.fetch_env!(:flirtual, :image_access_token)

      assert {post_variants("Bearer " <> token, Ecto.UUID.generate()),
              post_variants("Bearer wrong", Ecto.UUID.generate()),
              post_variants(nil, Ecto.UUID.generate())} == {201, 401, 401}
    end
  end

  describe "Classification.decide/2" do
    alias Flirtual.Media.Classification

    @safe %{"deepDanbooru" => %{"smile" => 0.9}}
    @nude %{"deepDanbooru" => %{"nude" => 0.9}}
    @none %{removals: [], matches: [], match_distance: nil, repeated: []}

    # Catches: a re-upload of a removed image only flagged instead of removed, or a removal
    # outranking a quarantine.
    test "a match with a removed image removes the re-upload, quarantines first" do
      removed = %Event{id: "removed", type: :image_removed}
      quarantined = %Event{id: "quarantined", type: :image_quarantined}

      assert Classification.decide(%{classifications: @nude, hash: 1}, %{
               @none
               | removals: [{removed, 0}, {quarantined, 3}]
             }) == [{:remove_reupload, quarantined, 3}]
    end

    # Catches: flags raised again for an image whose identical flag still stands, or the
    # hash not stored for a safe image.
    test "flags what a tag and a duplicate say, unless they already stand" do
      match = %Image{id: "match"}

      assert Classification.decide(%{classifications: @nude, hash: 5}, %{
               @none
               | matches: [match],
                 match_distance: 2
             }) == [{:set_hash, 5}, {:flag, :nsfw}, {:duplicate, [match], 2}]

      assert Classification.decide(%{classifications: @nude, hash: 5}, %{
               @none
               | matches: [match],
                 match_distance: 2,
                 repeated: [:flagged_image, :flagged_duplicate_image]
             }) == [{:set_hash, 5}]

      assert Classification.decide(%{classifications: @safe, hash: nil}, @none) == []
    end

    # Catches: "rating:questionable" flagging at any score, when only a confident one should.
    test "questionable only flags above 0.8" do
      assert {Classification.category(%{"deepDanbooru" => %{"rating:questionable" => 0.7}}),
              Classification.category(%{"deepDanbooru" => %{"rating:questionable" => 0.85}})} ==
               {:safe, :nsfw}
    end
  end

  describe "while a service is down" do
    defmodule Unavailable do
      def init(options), do: options
      def call(conn, _options), do: Plug.Conn.send_resp(conn, 503, "")
    end

    defp put_env!(key, value) do
      previous = Application.get_env(:flirtual, key)
      Application.put_env(:flirtual, key, value)
      on_exit(fn -> Application.put_env(:flirtual, key, previous) end)
    end

    defp drain(queue),
      do: Oban.drain_queue(queue: queue, with_safety: false, with_recursion: false)

    # Catches: a classifier outage using up an image's attempts, leaving it unclassified for good.
    test "classification waits for the classifier without spending an attempt", %{owner: owner} do
      server =
        start_supervised!(
          {Bandit, plug: Unavailable, ip: {0, 0, 0, 0, 0, 0, 0, 1}, port: 0, startup_log: false}
        )

      {:ok, {_address, port}} = ThousandIsland.listener_info(server)
      put_env!(:image_classification_origin, "http://[::1]:#{port}")
      put_env!(:image_access_token, "token")

      Oban.Testing.with_testing_mode(:manual, fn ->
        AshOban.run_trigger(image(profile_id: owner.id), :classify)
        assert %{snoozed: 1, failure: 0, discard: 0} = drain(:image_classification)
      end)
    end

    # Catches: stereo2spatial napping long enough that a stereo upload never gets converted.
    test "a spatial conversion waits for stereo2spatial without spending an attempt",
         %{owner: owner} do
      put_env!(:stereo2spatial_origin, "http://127.0.0.1:1")

      Oban.Testing.with_testing_mode(:manual, fn ->
        AshOban.run_trigger(image(profile_id: owner.id), :make_spatial)
        assert %{snoozed: 1, failure: 0, discard: 0} = drain(:image_spatial)
      end)
    end
  end
end
