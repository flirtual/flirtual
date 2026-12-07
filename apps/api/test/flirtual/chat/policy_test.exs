defmodule Flirtual.Chat.PolicyTest do
  @moduledoc """
  Who may read and write a conversation, written from the rule `Chat.authorize/3` held before
  the move to Ash: each row is a viewer and the conversation's state, the literal answer, and
  the bug it catches.
  """
  use Flirtual.ChatCase, async: false

  alias Flirtual.Chat

  # {bug, arrange, read?, write?}; arrange gets the two people in the conversation and returns
  # the viewer.
  @cases [
    {"people in a conversation are locked out of it", :participant, true, true},
    {"a conversation stays open with someone no longer visible", :match_hidden, false, false},
    {"moderators lose conversations with someone not visible", :moderator_match_hidden, true,
     true},
    {"being blocked leaves the conversation open", :blocked_by_match, false, false},
    {"blocking leaves the conversation open", :blocked_match, false, false},
    {"anyone can read a conversation they aren't in", :outsider, false, false},
    {"admins read any conversation", :admin, false, false},
    {"admins can't observe while a report is unreviewed, or can write while observing",
     :admin_unreviewed_report, true, false},
    {"admins keep observing after the report is reviewed", :admin_reviewed_report, false, false},
    {"moderators who aren't admins observe", :moderator_unreviewed_report, false, false},
    {"a closed conversation stays open to its people", :disbanded, false, false},
    {"a blocked admin reads their own conversation as an observer", :admin_participant_blocked,
     false, false}
  ]

  for {bug, arrange, read?, write?} <- @cases do
    test "#{arrange}: #{bug}", %{sender: sender, recipient: recipient} do
      viewer = Flirtual.Test.Accounts.reload!(arrange(unquote(arrange), sender, recipient))

      assert {unquote(arrange), match?({:ok, _}, Chat.get_conversation(@conversation, actor: viewer)),
              Chat.can_send_message?(viewer, @conversation, %{text: "hi"})} ==
               {unquote(arrange), unquote(read?), unquote(write?)}
    end
  end

  defp arrange(:participant, sender, _), do: sender

  defp arrange(:match_hidden, sender, recipient) do
    hide(recipient)
    sender
  end

  defp arrange(:moderator_match_hidden, sender, recipient) do
    hide(recipient)
    promote(sender, [:moderator])
  end

  defp arrange(:blocked_by_match, sender, recipient) do
    block(recipient, sender)
    sender
  end

  defp arrange(:blocked_match, sender, recipient) do
    block(sender, recipient)
    sender
  end

  defp arrange(:outsider, _, _), do: insert_user("outsider")
  defp arrange(:admin, _, _), do: insert_user("admin", tags: [:moderator, :admin])

  defp arrange(:admin_unreviewed_report, sender, recipient) do
    report(recipient, sender)
    insert_user("admin", tags: [:moderator, :admin])
  end

  defp arrange(:admin_reviewed_report, sender, recipient) do
    report(recipient, sender, true)
    insert_user("admin", tags: [:moderator, :admin])
  end

  defp arrange(:moderator_unreviewed_report, sender, recipient) do
    report(recipient, sender)
    insert_user("moderator", tags: [:moderator])
  end

  defp arrange(:disbanded, sender, _) do
    :ok = Chat.close_conversation(@conversation)
    sender
  end

  defp arrange(:admin_participant_blocked, sender, recipient) do
    report(sender, recipient)
    block(recipient, sender)
    promote(sender, [:moderator, :admin])
  end

  defp promote(user, tags), do: Ash.Seed.update!(user, %{tags: tags})

  # Bug: someone who deactivated their account, or hasn't read a moderator's warning, still
  # writing; or refused without the reason the app explains.
  test "writing needs an active account that has read its warnings", %{sender: sender} do
    for {fields, reason} <- [
          {%{deactivated_at: DateTime.utc_now()}, :account_deactivated},
          {%{moderator_message: "Be kind"}, :warning_unacknowledged}
        ] do
      viewer = sender |> Ash.Seed.update!(fields) |> Flirtual.Test.Accounts.reload!()
      {:error, error} = send_message(viewer)

      assert {Chat.Error.reason(error), Chat.can_send_message?(viewer, @conversation, %{text: "hi"})} ==
               {reason, false}

      Ash.Seed.update!(viewer, %{deactivated_at: nil, moderator_message: nil})
    end
  end

  test "someone else's unread conversations stay theirs", %{sender: sender, recipient: recipient} do
    {:ok, _} = send_message(sender)

    assert [%{conversation_id: @conversation}] = Chat.list_unread!(recipient.id, actor: recipient)
    assert Chat.list_unread!(recipient.id, actor: sender) == []
  end

  test "only the people in a conversation see who else is in it", %{
    sender: sender,
    recipient: recipient
  } do
    {:ok, conversations} = Chat.list_conversations(actor: sender, load: [:user_id])
    assert [%{id: @conversation, user_id: user_id}] = conversations
    assert user_id == recipient.id

    outsider = insert_user("outsider")
    assert {:ok, []} = Chat.list_conversations(actor: outsider)
  end
end
