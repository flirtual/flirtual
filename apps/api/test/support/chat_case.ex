defmodule Flirtual.ChatCase do
  @moduledoc "Two people in a conversation, `@conversation`, and helpers to set up who else is around."
  use ExUnit.CaseTemplate

  alias Flirtual.{Chat, Repo}
  alias Flirtual.Test.Accounts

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
    Accounts.user!(
      [email: "#{name}@chat.test", slug: "chattest#{name}", status: :visible, password_hash: "x"] ++
        attributes
    )
  end

  def block(profile, target),
    do:
      Ash.Seed.seed!(Flirtual.Matchmaking.Block, %{profile_id: profile.id, target_id: target.id})

  def report(user, target, reviewed? \\ false) do
    Ash.Seed.seed!(Flirtual.Moderation.Report, %{
      user_id: user.id,
      target_id: target.id,
      reason_id: "spam",
      status: if(reviewed?, do: :reviewed, else: :open),
      reviewed_at: if(reviewed?, do: DateTime.truncate(DateTime.utc_now(), :second))
    })
  end

  def hide(user), do: Ash.Seed.update!(user, %{status: :finished_profile})

  def send_message(sender, conversation_id \\ "chattest", attributes \\ %{}) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      Chat.send_message(
        conversation_id,
        Map.merge(%{text: "hello", client_id: Ecto.UUID.generate()}, attributes),
        actor: Accounts.reload!(sender)
      )
    end)
  end
end
