defmodule Flirtual.Accounts.Senders.ResetPassword do
  @moduledoc "Emails the link that resets a user's password, as AshAuthentication's reset sender."
  use AshAuthentication.Sender

  @impl true
  def send(user, token, _options) do
    with {:ok, _} <-
           Flirtual.User.Email.deliver(Flirtual.Users.get(user.id), :reset_password, token),
         do: :ok
  end
end

defmodule Flirtual.Accounts.Senders.ConfirmEmail do
  @moduledoc "Emails the link that confirms a user's email, as AshAuthentication's confirmation sender."
  use AshAuthentication.Sender

  @impl true
  def send(user, token, _options) do
    with {:ok, _} <-
           Flirtual.User.Email.deliver(Flirtual.Users.get(user.id), :confirm_email, token),
         do: :ok
  end
end

defmodule Flirtual.Accounts.Senders.MagicLink do
  @moduledoc """
  AshAuthentication's magic link strategy needs a sender, but nobody asks for a link: the only
  ones are minted into deletion reminders (`Flirtual.User.Email`), and its request action is
  never routed.
  """
  use AshAuthentication.Sender

  @impl true
  def send(_user, _token, _options),
    do: {:error, "magic links are only sent in deletion reminders"}
end
