defmodule Flirtual.Chat.Checks.Participates do
  @moduledoc """
  For generic actions: passes when the actor is still in the conversation the action's
  `conversation_id` (or the argument named by `argument`) names, whoever the other person is.
  """
  use Ash.Policy.SimpleCheck

  require Ash.Query

  alias Flirtual.Chat.Participant

  @impl true
  def describe(_), do: "the actor is still in the conversation the action names"

  @impl true
  def match?(%Flirtual.Accounts.User{id: user_id}, %{subject: input}, options) do
    conversation_id = Ash.ActionInput.get_argument(input, options[:argument] || :conversation_id)

    is_binary(conversation_id) and
      Participant
      |> Ash.Query.filter(
        conversation_id == ^conversation_id and user_id == ^user_id and is_nil(left_at)
      )
      |> Ash.exists?(authorize?: false)
  end

  def match?(_, _, _), do: false
end
