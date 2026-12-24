defmodule FlirtualWeb.UsersRestTest do
  @moduledoc """
  Users over HTTP: signing up, finding one, where the signed-in user stands with them, their
  own account, and deleting it. Turnstile and the stores answer from `Req.Test` stubs.
  """
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Flirtual.Test.Accounts, only: [ban!: 1, get_by: 2, session!: 1, user!: 1]
  import Flirtual.Test.Profiles
  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Accounts.User
  alias Flirtual.Matchmaking.LikesAndPasses
  alias Flirtual.Moderation.{Event, Hash}
  alias Flirtual.Repo

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    features = Application.get_env(:flirtual, :features)
    on_exit(fn -> Application.put_env(:flirtual, :features, features) end)
    Application.put_env(:flirtual, :features, Keyword.put(features, :login, ["email"]))

    # Cloudflare passes only the token "human".
    Req.Test.stub(Flirtual.Turnstile, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      Req.Test.json(conn, %{"success" => URI.decode_query(body)["response"] == "human"})
    end)

    # The stores know nobody, and tell the test what they were asked.
    test = self()

    Req.Test.stub(Flirtual.Billing, fn conn ->
      send(test, {:store, conn.method, conn.request_path})
      conn |> Plug.Conn.put_status(404) |> Req.Test.json(%{})
    end)

    # Sign-ups are limited per network, so each test signs up from its own.
    %{ip: "198.51.100.#{rem(System.unique_integer([:positive]), 250)}"}
  end

  defp sign_up(ip, body) do
    body =
      Map.merge(
        %{
          email: "new#{System.unique_integer([:positive])}@users.test",
          password: "a long enough password",
          service_agreement: true,
          notifications: false,
          captcha: "human"
        },
        body
      )

    build_conn()
    |> put_req_header("cf-connecting-ip", ip)
    |> put_req_header("content-type", "application/json")
    |> post("/v2/auth/sign-up", Jason.encode!(body))
  end

  defp signed_in_as(conn) do
    case conn |> recycle() |> get("/v2/session") do
      %{status: 200} = session -> json_response(session, 200)["user_id"]
      _ -> nil
    end
  end

  defp delete_as(user, path, body) do
    build_conn()
    |> init_test_session(user_token: session!(user).token)
    |> put_req_header("content-type", "application/json")
    |> delete(path, Jason.encode!(body))
  end

  defp get_as(user, path) do
    build_conn()
    |> init_test_session(user_token: session!(user).token)
    |> get(path)
  end

  defp post_as(user, path, body) do
    build_conn()
    |> init_test_session(user_token: session!(user).token)
    |> put_req_header("content-type", "application/json")
    |> post(path, Jason.encode!(body))
  end

  defp patch_as(user, path, body) do
    build_conn()
    |> init_test_session(user_token: session!(user).token)
    |> put_req_header("content-type", "application/json")
    |> patch(path, Jason.encode!(body))
  end

  defp error(conn),
    do: json_response(conn, conn.status)["errors"] |> hd() |> Map.take(["code", "fields"])

  defp years_ago(years), do: Date.add(Date.utc_today(), -round(years * 365.25))

  defp like(%{id: profile_id}, %{id: target_id}) do
    Ash.Seed.seed!(LikesAndPasses, %{
      profile_id: profile_id,
      target_id: target_id,
      type: :like,
      kind: :love
    })
  end

  defp get(id) do
    {:ok, user} = Ash.get(User, id, authorize?: false, not_found_error?: false)
    user
  end

  defp event!(filter),
    do: Event |> Ash.Query.filter_input(filter) |> Ash.read_one!(authorize?: false)

  defp set!(%{id: id}, fields), do: id |> get() |> Ash.Seed.update!(fields)

  describe "a profile by reference" do
    # Catches: the slug or id ignored, so some other profile comes back.
    test "finds the profile a slug or an id names" do
      [me, them] = [insert_user("me"), insert_user("them")]
      profile_of = &json_response(get_as(me, "/v2/profiles/#{&1}"), 200)["user_id"]

      assert {profile_of.("profilesthem"), profile_of.(them.id)} == {them.id, them.id}

      assert get_as(me, "/v2/profiles/profilesnobody").status == 404
    end
  end

  describe "reading" do
    # Catches: Premium read from the wrong entitlements, or hidden from the user who paid.
    test "tells users whether they have Premium" do
      [free, paid] = [insert_user("free"), insert_user("paid", premium: true)]

      assert {json_response(get_as(free, "/v2/users/#{free.id}"), 200)["premium"],
              json_response(get_as(paid, "/v2/users/#{paid.id}"), 200)["premium"]} ==
               {false, true}
    end

    # Catches: moderators seeing no matches or blocks, since they can't read other people's.
    test "moderators see how many matches someone has and how many have blocked them" do
      [them, match, blocker, moderator] = [
        insert_user("them"),
        insert_user("match"),
        insert_user("blocker"),
        insert_user("moderator", tags: [:moderator])
      ]

      match(them, match)
      Ash.Seed.seed!(Flirtual.Matchmaking.Block, %{profile_id: blocker.id, target_id: them.id})

      assert them.id
             |> Flirtual.Accounts.get_user!(
               actor: moderator,
               load: [:match_count, :blocked_by_count]
             )
             |> Map.take([:match_count, :blocked_by_count]) ==
               %{match_count: 1, blocked_by_count: 1}
    end
  end

  describe "relationship" do
    # Catches: a match not told, or told without the conversation to open.
    test "tells a match, with its conversation" do
      [me, them] = [insert_user("me"), insert_user("them")]
      match(me, them)

      body = json_response(get_as(me, "/v2/relationships/#{them.id}"), 200)

      assert {body["matched"], body["type"], body["kind"], is_binary(body["conversation_id"])} ==
               {true, "like", "love", true}
    end

    # Catches: who liked you told to everyone, when it's what Premium pays for.
    test "tells who liked you only to Premium users" do
      [free, premium, them] = [
        insert_user("free"),
        insert_user("premium", premium: true),
        insert_user("them")
      ]

      like(them, free)
      like(them, premium)

      assert {json_response(get_as(free, "/v2/relationships/#{them.id}"), 200)[
                "liked_me"
              ],
              json_response(get_as(premium, "/v2/relationships/#{them.id}"), 200)[
                "liked_me"
              ]} == {nil, "love"}
    end
  end

  describe "updating" do
    # Catches: a username saved without checking it's free and well formed, or one as long as an
    # id, which `/profiles/{id}` could no longer tell apart from one.
    test "takes a free, well-formed username, and refuses others" do
      [me, _them] = [insert_user("me"), insert_user("them")]
      path = "/v2/profiles/#{me.id}"

      assert {error(patch_as(me, path, %{slug: "profilesthem"})),
              error(patch_as(me, path, %{slug: "no spaces"})),
              error(patch_as(me, path, %{slug: String.duplicate("a", 22)})),
              json_response(patch_as(me, path, %{slug: "new_name"}), 200)["slug"]} ==
               {%{"code" => "slug_taken", "fields" => ["slug"]},
                %{"code" => "slug_invalid", "fields" => ["slug"]},
                %{"code" => "slug_invalid", "fields" => ["slug"]}, "new_name"}
    end

    # Catches: a form step saved without a field it requires.
    test "refuses a form that leaves out a field it requires" do
      me = insert_user("me")

      conn = patch_as(me, "/v2/users/#{me.id}", %{required: ["born_at"]})

      assert {conn.status, error(conn)["fields"]} == {400, ["born_at"]}
    end

    # Catches: a birthday from before anyone living, or from last week, accepted.
    test "refuses a birthday nobody using the app could have" do
      me = insert_user("me")

      assert error(patch_as(me, "/v2/users/#{me.id}", %{born_at: "1890-05-01"})) ==
               %{"code" => "invalid_age", "fields" => ["born_at"]}
    end

    # Catches: an underage birthday that isn't acted on, or is lost when it is.
    test "bans someone whose birthday makes them under 18, keeping it" do
      me = insert_user("me")
      born_at = years_ago(15)

      conn = patch_as(me, "/v2/users/#{me.id}", %{born_at: Date.to_iso8601(born_at)})
      user = get(me.id)

      assert {conn.status, error(conn)["code"], user.born_at, is_nil(user.banned_at)} ==
               {403, "banned_underage", born_at, false}
    end

    # Catches: an underage user left unbanned, or kept from /verify-age, because Discord or the
    # mailer was down; or a birthday saved without its ban, which a second save can't repair.
    test "bans someone under 18 while Discord and the mailer are down, posting and emailing later" do
      discord = Application.get_env(:flirtual, Flirtual.Discord)
      mailer = Application.get_env(:flirtual, Flirtual.Mailer)

      on_exit(fn ->
        Application.put_env(:flirtual, Flirtual.Discord, discord)
        Application.put_env(:flirtual, Flirtual.Mailer, mailer)
      end)

      Application.put_env(
        :flirtual,
        Flirtual.Discord,
        Keyword.put(discord || [], :webhook_moderation_actions, "webhook")
      )

      Application.put_env(
        :flirtual,
        Flirtual.Mailer,
        Keyword.put(mailer, :adapter, Flirtual.Moderation.ActionsTest.FailingMailer)
      )

      Req.Test.stub(Flirtual.Discord, &Plug.Conn.send_resp(&1, 500, "{}"))

      me = insert_user("me")
      born_at = years_ago(15)

      Oban.Testing.with_testing_mode(:manual, fn ->
        conn = patch_as(me, "/v2/users/#{me.id}", %{born_at: Date.to_iso8601(born_at)})
        user = get(me.id)

        assert {conn.status, error(conn)["code"], user.born_at, is_nil(user.banned_at)} ==
                 {403, "banned_underage", born_at, false}

        for listener <- ["post_automatic_ban", "email_automatic_ban"] do
          assert_enqueued(worker: AshOban.Signals.Worker, args: %{"listener" => listener})
        end
      end)
    end

    # Catches: someone who signed up under 18 and later turned it going unnoticed.
    test "flags someone who was under 18 when they signed up" do
      me = insert_user("me")

      set!(me, %{created_at: DateTime.add(DateTime.utc_now(), -730, :day)})

      conn = patch_as(me, "/v2/users/#{me.id}", %{born_at: Date.to_iso8601(years_ago(19))})

      assert {conn.status, event!(user_id: me.id).type} ==
               {200, :flagged_registered_underage}
    end

    # Catches: anyone able to change someone else's account.
    test "is only for the user themselves" do
      [me, them] = [insert_user("me"), insert_user("them")]

      assert patch_as(me, "/v2/users/#{them.id}", %{born_at: "1990-01-01"}).status in [403, 404]
      assert get(them.id).born_at == them.born_at
    end
  end

  # Catches: the tag in the path not reaching the action, or a tag put twice kept twice.
  test "an admin puts a tag on someone, and takes it off" do
    [them, admin] = [user!([]), user!(tags: [:admin])]
    path = "/v2/users/#{them.id}/tags/beta_tester"

    put_conn = fn ->
      build_conn()
      |> init_test_session(user_token: session!(admin).token)
      |> put(path)
    end

    put_conn.()
    put_conn.()
    put_twice = get(them.id).tags
    delete_as(admin, path, %{})

    assert {put_twice, get(them.id).tags} == {[:beta_tester], []}
  end

  describe "devices and announcements" do
    # Catches: a token added again each time the app starts, so pushes arrive twice.
    test "a push token is kept once" do
      me = Flirtual.Test.Accounts.user!()
      body = %{type: "fcm", token: "device-token"}

      for _ <- 1..2,
          do: assert(post_as(me, "/v2/users/#{me.id}/push-tokens", body).status == 200)

      assert get(me.id).fcm_tokens == ["device-token"]
    end

    # Catches: TalkJS called while adding the token, so its failure answers an error for a token
    # already saved, and the app's retry, finding the token, never reaches TalkJS.
    test "a push token reaches TalkJS by a job, whatever TalkJS answers" do
      me = Flirtual.Test.Accounts.user!()
      config = Application.get_env(:flirtual, Flirtual.Talkjs)
      on_exit(fn -> Application.put_env(:flirtual, Flirtual.Talkjs, config) end)

      Application.put_env(:flirtual, Flirtual.Talkjs,
        app_id: "app",
        access_token: "secret",
        req_options: [plug: {Req.Test, Flirtual.Talkjs}, retry: false]
      )

      Req.Test.stub(Flirtual.Talkjs, &Plug.Conn.send_resp(&1, 500, "{}"))

      status =
        Oban.Testing.with_testing_mode(:manual, fn ->
          post_as(me, "/v2/users/#{me.id}/push-tokens", %{type: "fcm", token: "device"}).status
        end)

      assert {status, get(me.id).fcm_tokens} == {200, ["device"]}

      assert_enqueued(
        worker: Flirtual.Accounts.PushNotifications.AshOban.Worker.SyncToTalkjs,
        args: %{"primary_key" => %{"preferences_id" => me.id}}
      )
    end

    # Catches: dismissing one announcement losing the others or their order, or news dismissed
    # without being recorded like any other notice.
    test "dismissing news keeps the rest, in order" do
      me = insert_user("me")
      set!(me, %{news: ["a", "b", "c"]})

      body = json_response(delete_as(me, "/v2/users/#{me.id}/notices/b", %{}), 200)
      assert {get(me.id).news, body["dismissed"]} == {["a", "c"], ["b"]}
    end

    # Catches: the badge count never cleared, or cleared without saying so.
    test "the push count resets" do
      me = insert_user("me")
      set!(me, %{push_count: 4})

      assert delete_as(me, "/v2/users/#{me.id}/notifications", %{}).status == 200
      assert get(me.id).push_count == 0
    end
  end

  describe "signing up" do
    # Catches: sign-up leaving NSFW unset, which the search index refuses, so a new account
    # never reaches anyone's queue once it's visible.
    test "makes an account search can index once it's visible", %{ip: ip} do
      :ok = AshManticore.DataLayer.create_table(Flirtual.Search.Profile)

      Oban.Testing.with_testing_mode(:manual, fn ->
        sign_up(ip, %{email: "indexed@users.test"})
        user = get_by(:email, "indexed@users.test")
        Ash.Seed.update!(user, %{status: :visible})

        assert Flirtual.Search.Document.sync([user.id]) == :ok
      end)
    end

    # Catches: a bare user row without the preferences and profile every account has (or
    # their notification, privacy and profile preferences rows), declining the newsletter
    # going unsaved, a sign-up that doesn't sign in, or an address nobody is asked to confirm.
    test "makes a whole account, signs in to it, and asks to confirm the email", %{ip: ip} do
      Oban.Testing.with_testing_mode(:manual, fn ->
        conn = sign_up(ip, %{email: "whole@users.test", notifications: false})

        user =
          :email
          |> get_by("whole@users.test")
          |> Ash.load!(
            [
              preferences: [:email_notifications, :push_notifications, :privacy],
              profile: :preferences
            ],
            authorize?: false
          )

        assert {conn.status, signed_in_as(conn)} == {201, user.id}

        assert {is_nil(user.profile.slug), is_nil(user.preferences),
                is_nil(user.email_confirmed_at)} == {false, false, true}

        assert {user.preferences.email_notifications.newsletter,
                user.preferences.push_notifications.newsletter, is_nil(user.preferences.privacy),
                is_nil(user.profile.preferences)} == {false, false, false, false}

        assert_enqueued(
          worker: Flirtual.ObanWorkers.Email,
          args: %{"user_id" => user.id, "kind" => "confirm_email"}
        )
      end)
    end

    # Catches: an account made for a taken address, a weak password, terms nobody accepted,
    # or a bot.
    test "refuses what it shouldn't make an account from", %{ip: ip} do
      insert_user("taken")

      for {body, error} <- [
            {%{email: "taken@profiles.test"}, %{"code" => "email_in_use", "fields" => ["email"]}},
            {%{password: "short"}, %{"code" => "password_too_short", "fields" => ["password"]}},
            {%{service_agreement: false},
             %{"code" => "service_agreement_required", "fields" => ["service_agreement"]}},
            {%{captcha: "robot"}, %{"code" => "turnstile_invalid", "fields" => ["captcha"]}}
          ] do
        conn = sign_up(ip, body)
        assert {body, conn.status, error(conn)} == {body, 400, error}
      end

      assert Ash.count!(User, authorize?: false) == 1
    end

    # Catches: accounts made without limit, or a refused form using one up.
    test "makes three accounts an hour from a network, counting only those made", %{ip: ip} do
      assert sign_up(ip, %{password: "short"}).status == 400
      for _ <- 1..3, do: assert(sign_up(ip, %{}).status == 201)

      conn = sign_up(ip, %{})
      assert {conn.status, error(conn)["code"]} == {429, "rate_limited"}
    end

    # Catches: the field only bots fill in going unread.
    test "flags an account whose hidden field came back filled in", %{ip: ip} do
      assert sign_up(ip, %{email: "bot@users.test", url: "https://spam.test"}).status == 201
      user = get_by(:email, "bot@users.test")

      assert event!(user_id: user.id).type == :flagged_honeypot
    end

    # Catches: password sign-up reachable on a deployment that doesn't offer it.
    test "is refused while email login isn't offered", %{ip: ip} do
      features = Application.get_env(:flirtual, :features)
      Application.put_env(:flirtual, :features, Keyword.put(features, :login, ["google"]))

      conn = sign_up(ip, %{})
      assert {conn.status, error(conn)["code"]} == {403, "email_login_disabled"}
    end
  end

  describe "deleting" do
    # Catches: the account left behind, no record of why they left, or the stores asked about
    # a customer by an id read after the row holding it was gone.
    test "deletes your account, recording why, and deletes its store customer" do
      saved = Flirtual.Test.Billing.configure!("chargebee-secret", "revenuecat-secret")
      on_exit(fn -> Flirtual.Test.Billing.restore!(saved) end)

      me = user!(password: "current password")
      revenuecat_id = Flirtual.LegacyShortUUID.encode!(Ecto.UUID.generate())
      set!(me, %{revenuecat_id: revenuecat_id})

      conn =
        delete_as(me, "/v2/users/#{me.id}", %{
          reason: "bad_matches",
          comment: "Nobody near me",
          current_password: "current password"
        })

      survey = event!(type: :exit_survey)

      assert {conn.status, get(me.id), survey.reason_id, survey.message} ==
               {204, nil, "bad_matches", "Nobody near me"}

      assert_received {:store, "DELETE", "/v1/subscribers/" <> ^revenuecat_id}
    end

    # Catches: an account deleted while its store customer is left behind, unfindable once the
    # row is gone; or a failed deletion still deleting its images.
    test "keeps the account, and its images, while a store fails, and deletes it once it answers" do
      saved = Flirtual.Test.Billing.configure!("chargebee-secret", "revenuecat-secret")
      on_exit(fn -> Flirtual.Test.Billing.restore!(saved) end)

      me = user!([])
      set!(me, %{revenuecat_id: Flirtual.LegacyShortUUID.encode!(Ecto.UUID.generate())})
      Flirtual.Test.Media.image(profile_id: me.id)
      Req.Test.stub(Flirtual.Billing, &Plug.Conn.send_resp(&1, 500, "{}"))

      conn =
        Oban.Testing.with_testing_mode(:manual, fn ->
          delete_as(me, "/v2/users/#{me.id}", %{reason: "bad_matches"})
        end)

      assert {conn.status, error(conn)["code"], is_nil(get(me.id))} ==
               {503, "account_deletion_failed", false}

      refute_enqueued(worker: Flirtual.ObanWorkers.DeleteImageObjects)

      Req.Test.stub(Flirtual.Billing, fn conn ->
        conn |> Plug.Conn.put_status(404) |> Req.Test.json(%{})
      end)

      status =
        Oban.Testing.with_testing_mode(:manual, fn ->
          delete_as(me, "/v2/users/#{me.id}", %{reason: "bad_matches"}).status
        end)

      assert {status, get(me.id)} == {204, nil}
      assert_enqueued(worker: Flirtual.ObanWorkers.DeleteImageObjects)
    end

    # Catches: anyone at an unlocked phone deleting the account without its password.
    test "refuses a wrong current password, keeping the account" do
      me = user!(password: "current password")

      conn =
        delete_as(me, "/v2/users/#{me.id}", %{
          reason: "bad_matches",
          current_password: "guess"
        })

      assert {conn.status, error(conn), is_nil(get(me.id))} ==
               {400, %{"code" => "invalid_password", "fields" => ["current_password"]}, false}
    end

    # Catches: someone leaving without saying why, now that an admin's deletion takes no reason.
    test "refuses deleting your own account without a reason, keeping it" do
      me = user!([])

      conn = delete_as(me, "/v2/users/#{me.id}", %{})

      assert {conn.status, error(conn)["fields"], is_nil(get(me.id))} == {400, ["reason"], false}
    end

    # Catches: a banned user deleting their account to free their email and sign up again.
    test "refuses a banned user deleting their own account, keeping it" do
      banned = user!([])
      ban!(banned)

      conn = delete_as(banned, "/v2/users/#{banned.id}", %{reason: "bad_matches"})

      assert {conn.status, is_nil(get(banned.id))} == {403, false}
    end

    # Catches: an admin's deletion of a banned account erasing what would recognise them.
    test "a banned account's hashes outlive it, and anyone else's go with it" do
      [banned, other, admin] = [user!([]), user!([]), user!(tags: [:admin, :moderator])]
      ban!(banned)

      for user <- [banned, other],
          do: Ash.Seed.seed!(Hash, %{user_id: user.id, type: "email", hash: "hash-#{user.id}"})

      assert delete_as(admin, "/v2/users/#{banned.id}", %{}).status == 204
      assert delete_as(other, "/v2/users/#{other.id}", %{reason: "bad_matches"}).status == 204

      assert Hash |> Ash.read!() |> Enum.map(& &1.hash) == ["hash-#{banned.id}"]
    end

    # Bug: a banned account's images detached from it before their files were looked up, so
    # the files stayed in storage for good.
    test "a banned account's image files are deleted, though their hashes outlive it" do
      [banned, admin] = [user!([]), user!(tags: [:admin, :moderator])]
      ban!(banned)
      image = Flirtual.Test.Media.image(profile_id: banned.id, hash: 123_456)

      status =
        Oban.Testing.with_testing_mode(:manual, fn ->
          delete_as(admin, "/v2/users/#{banned.id}", %{}).status
        end)

      assert [%{args: %{"objects" => objects}}] =
               all_enqueued(worker: Flirtual.ObanWorkers.DeleteImageObjects)

      kept = Ash.get!(Flirtual.Media.Image, image.id, authorize?: false)

      assert {status, Enum.sort(objects), kept.hash, kept.profile_id} ==
               {204,
                image
                |> Flirtual.Media.Storage.objects()
                |> Enum.map(&Tuple.to_list/1)
                |> Enum.sort(), 123_456, nil}
    end

    # Catches: anyone able to delete someone else, an admin's deletion going unrecorded, or an
    # admin asked for the password of the account they're deleting.
    test "deletes someone else's account only for an admin, recording who" do
      [them, me, admin] = [
        user!(status: :visible, password: "their password"),
        user!([]),
        user!(tags: [:admin, :moderator])
      ]

      assert delete_as(me, "/v2/users/#{them.id}", %{}).status in [403, 404]
      assert delete_as(admin, "/v2/users/#{them.id}", %{}).status == 204

      assert {get(them.id), event!(type: :deleted).moderator_id} ==
               {nil, admin.id}
    end
  end
end
