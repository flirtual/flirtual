defmodule Flirtual.Accounts.Senders.ResetPassword do
  @moduledoc "Emails the link that resets a user's password, as AshAuthentication's reset sender."
  use AshAuthentication.Sender

  @impl true
  def send(user, token, _options) do
    with {:ok, _} <- Flirtual.Accounts.Email.deliver(user, :reset_password, token), do: :ok
  end
end

defmodule Flirtual.Accounts.Senders.ConfirmEmail do
  @moduledoc "Emails the link that confirms a user's email, as AshAuthentication's confirmation sender."
  use AshAuthentication.Sender

  @impl true
  def send(user, token, _options) do
    with {:ok, _} <- Flirtual.Accounts.Email.deliver(user, :confirm_email, token), do: :ok
  end

  @doc """
  Emails the user a link that confirms their current email. The token holds that email
  (`Flirtual.Accounts.Validations.ConfirmsCurrentEmail`), so it can't confirm a later one.
  """
  def deliver(%{id: user_id}) do
    user = Ash.get!(Flirtual.Accounts.User, user_id, authorize?: false)
    strategy = AshAuthentication.Info.strategy!(Flirtual.Accounts.User, :confirm_email)
    {sender, options} = strategy.sender

    # The token keeps the fields a changeset changes, and setting the email it already has
    # changes nothing, so it is set from none.
    changeset =
      %{user | email: nil}
      |> Ash.Changeset.new()
      |> Ash.Changeset.force_change_attribute(:email, user.email)

    with {:ok, token} <-
           AshAuthentication.AddOn.Confirmation.confirmation_token(strategy, changeset, user),
         :ok <- sender.send(user, token, options) do
      {:ok, token}
    end
  end
end

defmodule Flirtual.Accounts.Senders.MagicLink do
  @moduledoc """
  AshAuthentication's magic link strategy needs a sender, but nobody asks for a link: the only
  ones are minted into deletion reminders (`Flirtual.Accounts.Email`), and its request action is
  never routed.
  """
  use AshAuthentication.Sender

  @impl true
  def send(_user, _token, _options),
    do: {:error, "magic links are only sent in deletion reminders"}
end

defmodule Flirtual.Accounts.Senders.PhoneCode do
  @moduledoc """
  Texts a phone sign-in code, as AshAuthentication's OTP sender: to the user's number, or to
  the number someone is signing up with.
  """
  use AshAuthentication.Sender

  @impl true
  def send(%{phone_number: phone_number}, code, options), do: send(phone_number, code, options)

  def send(phone_number, code, _options) when is_binary(phone_number) do
    with {:ok, _} <- Flirtual.Notify.send_code(phone_number, code), do: :ok
  end
end
