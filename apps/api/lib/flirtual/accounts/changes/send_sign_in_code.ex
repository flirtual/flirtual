defmodule Flirtual.Accounts.Changes.SendSignInCode do
  @moduledoc """
  Emails a sign-in's new code to its account, ten every twelve hours for each account; refused
  as `verification_rate_limit` past that, or `verification_email_failed` if it can't be sent.
  """
  use Ash.Resource.Change

  alias Flirtual.Accounts.Login
  alias Flirtual.Errors.Failed
  alias Flirtual.Accounts
  alias Flirtual.Accounts.Email

  @twelve_hours :timer.hours(12)

  @impl true
  def change(changeset, _options, _context) do
    changeset
    |> Ash.Changeset.before_action(&limit/1)
    |> Ash.Changeset.after_action(fn changeset, verification ->
      with %Accounts.User{} = user <-
             Accounts.get_user!(changeset.context.user_id,
               authorize?: false,
               not_found_error?: false
             ),
           {:ok, _} <- Email.deliver(user, :verification_code, verification.code) do
        {:ok, verification}
      else
        _ -> {:error, Failed.exception(status: 502, code: :verification_email_failed)}
      end
    end)
  end

  defp limit(changeset) do
    %{user_id: user_id} = Ash.get!(Login, Ash.Changeset.get_attribute(changeset, :login_id))

    case ExRated.check_rate("send_verification:#{user_id}", @twelve_hours, 10) do
      {:ok, _count} ->
        Ash.Changeset.set_context(changeset, %{user_id: user_id})

      {:error, _count} ->
        Ash.Changeset.add_error(
          changeset,
          Failed.exception(status: 429, code: :verification_rate_limit)
        )
    end
  end
end
