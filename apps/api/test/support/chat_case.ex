defmodule Flirtual.ChatCase do
  @moduledoc "Two people in a conversation, `@conversation`, and helpers to set up who else is around."
  use ExUnit.CaseTemplate

  alias Flirtual.{Chat, LegacyShortUUID, Repo, User, Users}

  using do
    quote do
      import Flirtual.ChatCase
      @conversation "chattest"
    end
  end

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

    sender = insert_user("sender")
    recipient = insert_user("recipient")

    {:ok, _} =
      Chat.open_conversation([sender.id, recipient.id], :love, %{
        id: "chattest",
        with_match_message: false
      })

    %{sender: sender, recipient: recipient}
  end

  def insert_user(name, attributes \\ []) do
    user =
      Repo.insert!(
        struct(
          %User{
            email: "#{name}@chat.test",
            slug: "chattest#{name}",
            status: :visible,
            password_hash: "x"
          },
          attributes
        )
      )

    Repo.insert_all(Flirtual.User.Profile, [
      %{user_id: user.id, updated_at: DateTime.truncate(DateTime.utc_now(), :second)}
    ])

    Users.get(user.id, [])
  end

  def block(profile, target) do
    Repo.insert_all(Flirtual.User.Profile.Block, [
      %{
        id: LegacyShortUUID.generate(),
        profile_id: profile.id,
        target_id: target.id,
        created_at: DateTime.truncate(DateTime.utc_now(), :second)
      }
    ])
  end

  def report(user, target, reviewed? \\ false) do
    Ash.Seed.seed!(Flirtual.Moderation.Report, %{
      user_id: user.id,
      target_id: target.id,
      reason_id: "spam",
      status: if(reviewed?, do: :reviewed, else: :open),
      reviewed_at: if(reviewed?, do: DateTime.truncate(DateTime.utc_now(), :second))
    })
  end

  def hide(user) do
    import Ecto.Query
    User |> where(id: ^user.id) |> Repo.update_all(set: [status: :finished_profile])
  end

  def send_message(sender, conversation_id \\ "chattest", attributes \\ %{}) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      Chat.send_message(
        conversation_id,
        Map.merge(%{text: "hello", client_id: Ecto.UUID.generate()}, attributes),
        actor: Users.get(sender.id, [])
      )
    end)
  end
end
