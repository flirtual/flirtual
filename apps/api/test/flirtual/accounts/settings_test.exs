defmodule Flirtual.Accounts.SettingsTest do
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Ash.Signals.Test

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Accounts, Moderation, Repo}
  alias Flirtual.Accounts.{Preferences, PushNotifications, Sessions, User}
  alias Flirtual.Errors.InvalidInput
  alias Flirtual.Test.Accounts, as: Fixtures

  # Not in Have I Been Pwned, which the leaked-password rule asks.
  @new_password "Ash accounts settings 7f3c9e"

  setup do
    :ok = Sandbox.checkout(Repo)
    %{owner: Fixtures.user!(password: "the old password")}
  end

  defp manually(fun), do: Oban.Testing.with_testing_mode(:manual, fun)

  defp get!(resource, id), do: Ash.get!(resource, id, authorize?: false)

  # Each refusal as `{field, code}`, the pair the frontend shows under a field.
  defp refusals({:error, %Ash.Error.Invalid{errors: errors}}),
    do: for(%InvalidInput{field: field, code: code} <- errors, do: {field, code})

  describe "preferences" do
    # Bug: an accept list missing a field the settings pages send, so it silently isn't saved.
    test "saving them stores them and reindexes the user", %{owner: owner} do
      user_id = owner.id

      assert_emits_signal(Flirtual.Accounts.Signals, :user_changed, %{user_id: ^user_id}, fn ->
        manually(fn ->
          Accounts.update_preferences!(
            get!(Preferences, owner.id),
            %{theme: :dark, nsfw: true, language: "ja"},
            actor: owner
          )
        end)
      end)

      preferences = get!(Preferences, owner.id)
      assert {preferences.theme, preferences.nsfw, preferences.language.id} == {:dark, true, "ja"}
    end

    # Bug: a language field that takes any string, which the frontend can't load.
    test "a language the app doesn't ship is refused", %{owner: owner} do
      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.update_preferences(get!(Preferences, owner.id), %{language: "zz"},
                 actor: owner
               )
    end

    # Bug: dismissing by replacing the list, or appending a key already there.
    test "dismissing keeps what was dismissed before, and each key once", %{owner: owner} do
      preferences = get!(Preferences, owner.id)

      for key <- ["first", "second", "first"],
          do: Accounts.dismiss_notice!(preferences, key, actor: owner)

      assert Enum.sort(get!(Preferences, owner.id).dismissed) == ["first", "second"]
    end
  end

  describe "push notifications" do
    # Bug: TalkJS keeps sending message pushes after they're turned off.
    test "turning message notifications off syncs TalkJS, and other changes don't",
         %{owner: owner} do
      manually(fn ->
        push = get!(PushNotifications, owner.id)
        push = Accounts.update_push_notifications!(push, %{likes: false}, actor: owner)
        refute_enqueued(worker: PushNotifications.AshOban.Worker.SyncToTalkjs)

        Accounts.update_push_notifications!(push, %{messages: false}, actor: owner)
        assert_enqueued(worker: PushNotifications.AshOban.Worker.SyncToTalkjs)
      end)
    end
  end

  describe "password" do
    # Bug: signing out the session that made the change, or leaving the others signed in.
    test "changing it keeps only the session it came from, and emails the user",
         %{owner: owner} do
      current = Fixtures.session!(owner)
      other = Fixtures.session!(owner)

      manually(fn ->
        Accounts.update_password!(
          get!(User, owner.id),
          @new_password,
          @new_password,
          %{current_password: "the old password"},
          actor: owner,
          context: %{session: current}
        )

        assert_enqueued(
          worker: Flirtual.ObanWorkers.Email,
          args: %{"user_id" => owner.id, "kind" => "password_changed"}
        )
      end)

      assert "$argon2id$" <> _ = hash = get!(User, owner.id).password_hash
      assert Flirtual.User.valid_password?(hash, @new_password)

      assert {Sessions.active?(current.id, owner.id), Sessions.active?(other.id, owner.id)} ==
               {true, false}
    end

    # Bug: a rule dropped or checking the wrong field, which the form would show nowhere.
    test "each rule refuses its own field" do
      for {password, confirmation, current, expected} <- [
            {@new_password, @new_password, "not my password",
             [{:current_password, :invalid_password}]},
            {"short", "short", "the old password", [{:password, :password_too_short}]},
            {String.duplicate("x", 257), String.duplicate("x", 257), "the old password",
             [{:password, :password_too_long}]},
            {@new_password, "a typo", "the old password",
             [{:password_confirmation, :password_does_not_match}]},
            {"the old password", "the old password", "the old password",
             [{:password, :password_must_be_different}]}
          ] do
        owner = Fixtures.user!(password: "the old password")

        result =
          Accounts.update_password(
            get!(User, owner.id),
            password,
            confirmation,
            %{current_password: current},
            actor: owner
          )

        assert {password, refusals(result)} == {password, expected}
      end
    end

    # Bug: the cap left at the 72 bytes bcrypt read, refusing long passphrases.
    test "a 256-byte password is accepted", %{owner: owner} do
      password = "7f3c9e" <> String.duplicate("x", 250)

      assert {:ok, _} =
               manually(fn ->
                 Accounts.update_password(
                   get!(User, owner.id),
                   password,
                   password,
                   %{current_password: "the old password"},
                   actor: owner
                 )
               end)
    end

    # Bug: refusals reaching the client as a generic `invalid_argument` it can't translate.
    test "a refusal reaches the client as its code and field", %{owner: owner} do
      {:error, error} =
        Accounts.update_password(
          get!(User, owner.id),
          @new_password,
          @new_password,
          %{current_password: "not my password"},
          actor: owner
        )

      assert {400, %{errors: [%{code: "invalid_password", fields: ["current_password"]}]}} =
               AshRest.Error.response(error)
    end

    # Bug: asking for a current password an account without one can't give.
    test "an account without a password sets one without it" do
      owner = Fixtures.user!()

      manually(fn ->
        Accounts.update_password!(get!(User, owner.id), @new_password, @new_password,
          actor: owner
        )
      end)

      assert Flirtual.User.valid_password?(get!(User, owner.id).password_hash, @new_password)
    end
  end

  describe "email" do
    # Bug: keeping the old confirmation, so an unconfirmed address counts as confirmed.
    test "changing it unconfirms the account and sends a confirmation link", %{owner: owner} do
      Repo.update!(Ecto.Changeset.change(owner, email_confirmed_at: ~U[2026-12-01 00:00:00Z]))
      old_email = owner.email

      manually(fn ->
        Accounts.update_email!(
          get!(User, owner.id),
          "new@accounts.test",
          %{email_confirmation: "new@accounts.test", current_password: "the old password"},
          actor: owner
        )

        assert_enqueued(
          worker: Flirtual.ObanWorkers.Email,
          args: %{"user_id" => owner.id, "kind" => "confirm_email"}
        )
      end)

      user = get!(User, owner.id)

      assert {user.email, user.previous_email, user.email_confirmed_at} ==
               {"new@accounts.test", old_email, nil}
    end

    # Bug: a rule dropped or checking the wrong field, which the form would show nowhere.
    test "each rule refuses its own field" do
      taken = Fixtures.user!().email
      Moderation.create_flag!(:email, "flagged.test", authorize?: false)

      for {email, confirmation, expected} <- [
            {"not an address", nil, [{:email, :must_be_a_valid_email_address}]},
            {"new@accounts.test", "other@accounts.test",
             [{:email_confirmation, :does_not_match_confirmation}]},
            {"new@accounts.test", "", [{:email_confirmation, :does_not_match_confirmation}]},
            {:own, nil, [{:email, :email_must_be_different}]},
            {"someone@flagged.test", nil, [{:email, :email_domain_blocked}]},
            {taken, nil, [{:email, :email_in_use}]}
          ] do
        owner = Fixtures.user!(password: "the old password")
        email = if email == :own, do: owner.email, else: email

        result =
          Accounts.update_email(
            get!(User, owner.id),
            email,
            %{email_confirmation: confirmation, current_password: "the old password"},
            actor: owner
          )

        assert {email, refusals(result)} == {email, expected}
      end
    end
  end

  describe "deactivation" do
    # Bug: leaving the stored status alone, so a deactivated user stays in matchmaking.
    test "deactivating recomputes the user's status", %{owner: owner} do
      Repo.update!(Ecto.Changeset.change(owner, status: :visible))

      user_id = owner.id

      assert_emits_signal(Flirtual.Accounts.Signals, :user_changed, %{user_id: ^user_id}, fn ->
        manually(fn -> Accounts.deactivate_user!(get!(User, owner.id), actor: owner) end)
      end)

      assert get!(User, owner.id).status == :registered
    end

    # Bug: a second deactivation moving the date the account went away.
    test "deactivating again keeps the first date, and reactivating clears it",
         %{owner: owner} do
      first = ~U[2026-12-01 00:00:00Z]
      Repo.update!(Ecto.Changeset.change(owner, deactivated_at: first))

      manually(fn ->
        assert Accounts.deactivate_user!(get!(User, owner.id), actor: owner).deactivated_at ==
                 first

        assert Accounts.reactivate_user!(get!(User, owner.id), actor: owner).deactivated_at == nil
      end)

      assert get!(User, owner.id).deactivated_at == nil
    end

    # Bug: the "not already deactivated" guard skipping a first deactivation too.
    test "a first deactivation records when", %{owner: owner} do
      Repo.update!(Ecto.Changeset.change(owner, deactivated_at: nil))

      manually(fn -> Accounts.deactivate_user!(get!(User, owner.id), actor: owner) end)

      assert %DateTime{} = get!(User, owner.id).deactivated_at
    end
  end
end
