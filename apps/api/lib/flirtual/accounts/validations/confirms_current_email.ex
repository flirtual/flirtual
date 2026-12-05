defmodule Flirtual.Accounts.Validations.ConfirmsCurrentEmail do
  @moduledoc """
  A confirmation token confirms the email it was sent to, and only while that is still the
  user's. An email change takes effect at once, so a link mailed to an earlier address must not
  confirm the one that replaced it.
  """
  use Ash.Resource.Validation

  alias AshAuthentication.AddOn.Confirmation
  alias AshAuthentication.{Info, Jwt}
  alias Flirtual.Errors.InvalidInput

  @impl true
  def validate(changeset, _options, context) do
    {:ok, strategy} = Info.strategy_for_action(changeset.resource, changeset.action.name)

    with token when is_binary(token) <- Ash.Changeset.get_argument(changeset, :confirm),
         {:ok, %{"jti" => jti}} <- Jwt.peek(token),
         {:ok, %{"email" => email}} <-
           Confirmation.Actions.get_changes(strategy, jti, Ash.Context.to_opts(context)),
         true <- same_address?(email, changeset.data.email) do
      :ok
    else
      _ -> {:error, InvalidInput.exception(field: :confirm, code: :invalid_token)}
    end
  end

  defp same_address?(a, b) when is_binary(a) and is_binary(b),
    do: String.downcase(a) == String.downcase(b)

  defp same_address?(_, _), do: false
end
