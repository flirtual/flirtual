defmodule Flirtual.Chat.Checks.ReachesConversation do
  @moduledoc """
  For generic actions: passes when the actor may reach the conversation the action's
  `conversation_id` (or `id`, with `argument: :id`) names, by `Flirtual.Chat.Checks.Reachable`.
  """
  use Ash.Policy.SimpleCheck

  require Ash.Query

  alias Flirtual.Chat.Checks.Reachable
  alias Flirtual.Chat.Conversation

  @impl true
  def describe(options),
    do: "the actor may #{options[:access] || :read} the conversation the action names"

  @impl true
  def match?(%Flirtual.Accounts.User{} = actor, %{subject: input}, options) do
    conversation_id = Ash.ActionInput.get_argument(input, options[:argument] || :conversation_id)

    is_binary(conversation_id) and
      Conversation
      |> Ash.Query.filter(id == ^conversation_id)
      |> Ash.Query.filter(^Reachable.conversation_filter(actor, options[:access] || :read))
      |> Ash.exists?(authorize?: false)
  end

  def match?(_, _, _), do: false
end
