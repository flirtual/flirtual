defmodule Flirtual.Chat do
  @moduledoc """
  The built-in chat, used when TalkJS isn't configured: conversations, their participants'
  read state, messages and reactions. Who may reach a conversation is one rule,
  `Flirtual.Chat.Checks.Reachable`, behind every read and write; realtime delivery is
  `Flirtual.Chat.Broadcast`, over the channels in `FlirtualWeb.ChatSocket`.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain, Ash.Policy.Authorizer]

  alias Flirtual.Chat.{Broadcast, Conversation, Message, Participant, TalkjsConversation}

  rest do
    routes do
      base_route "/conversations", Conversation do
        index :list, operation_id: "listConversations", include: [:last_message]
        get :read, include: [:last_message]
        post :create_chat_token, route: "/token", operation_id: "createChatToken"
        post :observe, route: "/observe"
        delete :leave
      end

      base_route "/talkjs/conversations", TalkjsConversation do
        get :list, route: "/", operation_id: "listTalkjsConversations"
        get :get, route: "/:id", operation_id: "getTalkjsConversation"
        post :observe, route: "/observe", operation_id: "observeTalkjsConversation"
        post :mark_all_read, route: "/read", operation_id: "markTalkjsConversationsRead"
        delete :leave, route: "/:id", operation_id: "leaveTalkjsConversation"
      end

      base_route "/conversations", Message do
        # Notification replies, which can't hold the chat socket open; the app sends over it.
        post :send, route: "/:conversation_id/messages", operation_id: "sendMessage"
      end

      base_route "/conversations", Participant do
        post :mark_conversations_read, route: "/read", operation_id: "markConversationsRead"
        post :mark_read, route: "/:conversation_id/read", operation_id: "markConversationRead"
      end
    end
  end

  resources do
    resource Conversation do
      define :get_conversation, action: :read, get_by: [:id]
      define :list_conversations, action: :list

      define :open_conversation,
        action: :open,
        args: [:user_ids, :kind],
        default_options: [authorize?: false]

      define :close_conversation,
        action: :close,
        args: [:id],
        default_options: [authorize?: false]

      define :close_between,
        action: :close_between,
        args: [:user_id, :target_id],
        default_options: [authorize?: false]

      define :leave_conversation, action: :leave, args: [:id]
      define :observe_conversation, action: :observe, args: [:user_id, :target_id]
      define :create_chat_token
    end

    resource Participant do
      define :list_unread, action: :unread, args: [:user_id]
      define :mark_conversation_read, action: :mark_read, args: [:conversation_id]
      define :mark_conversations_read

      define :announce_visibility,
        action: :announce_visibility,
        args: [:user_id],
        default_options: [authorize?: false]

      define :delete_user_conversations,
        action: :delete_for_user,
        args: [:user_id],
        default_options: [authorize?: false]
    end

    resource Message do
      define :get_message, action: :read, get_by: [:id]
      define :list_messages, action: :history, args: [:conversation_id]

      define :list_message_changes,
        action: :changed_since,
        args: [:conversation_id, :after_version]

      define :send_message, action: :send, args: [:conversation_id]

      define :send_system_message,
        action: :send_system,
        args: [:conversation_id, :text],
        default_options: [authorize?: false]

      define :edit_message, action: :edit, args: [:conversation_id, :id, :text]
      define :delete_message, action: :delete, args: [:conversation_id, :id]
      define :react_to_message, action: :react, args: [:conversation_id, :id, :emoji, :add]
    end

    resource Flirtual.Chat.Reaction
    resource TalkjsConversation
  end

  policies do
    policy always() do
      authorize_if Flirtual.Checks.ActorNotBanned
    end
  end

  @match_message "It's a match!"

  @doc "Whether the built-in chat serves conversations, rather than TalkJS."
  def enabled?, do: not Flirtual.Talkjs.configured?()

  @doc "The text of the system message that opens a match's conversation."
  def match_message, do: @match_message

  @doc "The id of the conversation between two people, the same one TalkJS gives it."
  def conversation_id(user_id, target_id),
    do: Flirtual.Talkjs.new_conversation_id(user_id, target_id)

  @doc "Closes the conversation between two people on every open client, as a block does."
  def broadcast_closed_between(user_id, target_id) do
    conversation_id = conversation_id(user_id, target_id)
    Broadcast.closed(conversation_id)
    Enum.each([user_id, target_id], &Broadcast.conversation(&1, conversation_id))
  end

  @doc "Tells a person's matches, in a job, that they became visible or stopped being visible."
  def visibility_changed(user_id) do
    if enabled?() do
      {:ok, _} =
        %{"user_id" => user_id} |> Flirtual.ObanWorkers.ChatVisibility.new() |> Oban.insert()
    end

    :ok
  end

  defdelegate disconnect(user_id), to: Broadcast

  @doc """
  Tells everyone who shared a conversation with a deleted person that it is gone, after
  `delete_user_conversations/1` removed them.
  """
  def announce_deleted_conversations(user_id, conversations) do
    conversations
    |> Enum.map(& &1.conversation_id)
    |> Enum.uniq()
    |> Enum.each(&Broadcast.closed/1)

    Enum.each(conversations, fn %{conversation_id: conversation_id, user_id: other_id} ->
      Broadcast.conversation(other_id, conversation_id)
    end)

    Broadcast.disconnect(user_id)
  end
end
