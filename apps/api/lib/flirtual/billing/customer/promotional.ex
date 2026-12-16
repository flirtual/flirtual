defmodule Flirtual.Billing.Customer.Promotional do
  @moduledoc "Grants or revokes a user's promotional Premium, as an admin."
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.Billing.{Entitlement, Errors}

  @impl true
  def run(input, options, context) do
    user_id = input.arguments.user_id
    opts = Ash.Context.to_opts(context)

    if options[:grant] do
      with {:ok, _} <-
             Entitlement
             |> Ash.Changeset.for_create(:grant_promotional, %{user_id: user_id}, opts)
             |> Ash.create(),
           do: :ok
    else
      Entitlement
      |> Ash.Query.filter(user_id == ^user_id and store == :promotional and kind == :one_time)
      |> Ash.read_one!(authorize?: false)
      |> case do
        nil ->
          {:error, Errors.NotPromotional.exception([])}

        entitlement ->
          with {:ok, _} <- Ash.update(entitlement, %{}, [action: :revoke_promotional] ++ opts),
               do: :ok
      end
    end
  end
end
