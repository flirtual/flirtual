defmodule Flirtual.Accounts.Changes.DeleteFromServices do
  use Ash.Resource.Change

  require Logger

  alias Flirtual.{Accounts, Billing, Listmonk, Talkjs}
  alias Flirtual.Errors.Failed

  @impl true
  def change(changeset, options, _context) do
    user = changeset.data
    retained? = Keyword.get(options, :retained?, false)

    changeset
    |> forget_listmonk_id(retained?)
    |> Ash.Changeset.after_action(fn _changeset, result ->
      case delete(user, retained?) do
        :ok ->
          {:ok, result}

        {:error, reason} ->
          Logger.error("Account #{user.id} not deleted: #{inspect(reason)}")
          {:error, Failed.exception(status: 503, code: :account_deletion_failed)}
      end
    end)
  end

  defp forget_listmonk_id(changeset, true = _retained?),
    do: Ash.Changeset.force_change_attribute(changeset, :listmonk_id, nil)

  defp forget_listmonk_id(changeset, false), do: changeset

  defp delete(user, true = _retained?) do
    with :ok <- delete_subscriber(user),
         :ok <- Billing.cancel_customer_subscriptions(user.chargebee_id, user.revenuecat_id),
         do: hide_talkjs_user(user.id)
  end

  defp delete(user, false) do
    with :ok <- delete_subscriber(user),
         :ok <- Billing.forget_customer(user.chargebee_id, user.revenuecat_id),
         do: delete_talkjs_user(user.id)
  end

  defp delete_subscriber(user) do
    if Listmonk.configured?() do
      case Listmonk.delete_subscriber(%{listmonk_id: user.listmonk_id, email: user.email}) do
        {:ok, _} -> :ok
        error -> {:error, {:listmonk, error}}
      end
    else
      :ok
    end
  end

  defp hide_talkjs_user(user_id) do
    if Talkjs.configured?() do
      case user_id |> Accounts.get_user!(authorize?: false) |> Talkjs.update_user() do
        {:ok, _} -> :ok
        error -> {:error, {:talkjs, error}}
      end
    else
      :ok
    end
  end

  defp delete_talkjs_user(user_id) do
    if Talkjs.configured?() do
      case Talkjs.delete_user(user_id) do
        {:ok, _} -> :ok
        error -> {:error, {:talkjs, error}}
      end
    else
      :ok
    end
  end
end
