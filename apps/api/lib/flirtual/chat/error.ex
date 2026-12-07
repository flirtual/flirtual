defmodule Flirtual.Chat.Error do
  @moduledoc """
  Why a chat action refused, as the reason clients are sent: `empty_message`,
  `message_too_long`, `invalid_message`, `invalid_client_id`, `invalid_emoji`,
  `too_many_reactions`, `message_not_found`, `rate_limited`, `chat_disabled`; and, from the
  policies, `account_deactivated` and `warning_unacknowledged`.
  """
  use Splode.Error, fields: [:reason], class: :invalid

  alias Flirtual.Accounts.Errors.AccountDeactivated
  alias Flirtual.Moderation.Errors.WarningUnacknowledged

  def message(%{reason: reason}), do: "Chat refused: #{reason}"

  @doc "The reason in an action's error, or `:not_found` when it was refused access."
  def reason(%__MODULE__{reason: reason}), do: reason

  def reason(%{errors: errors}) when is_list(errors) do
    Enum.find_value(errors, :internal_server_error, fn
      %__MODULE__{reason: reason} -> reason
      %AccountDeactivated{} -> :account_deactivated
      %WarningUnacknowledged{} -> :warning_unacknowledged
      %Ash.Error.Forbidden.Policy{} -> :not_found
      %Ash.Error.Query.NotFound{} -> :not_found
      _ -> nil
    end)
  end

  def reason(_), do: :internal_server_error

  defimpl AshRest.ToRestError do
    @statuses %{
      message_not_found: 404,
      rate_limited: 429,
      chat_disabled: 404
    }

    def to_rest_error(%{reason: reason}) do
      %AshRest.Error{
        status: Map.get(@statuses, reason, 400),
        code: Atom.to_string(reason),
        message: reason |> Atom.to_string() |> String.replace("_", " ") |> String.capitalize()
      }
    end
  end
end
