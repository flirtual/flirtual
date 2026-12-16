defmodule Flirtual.Connections.Screen do
  @moduledoc """
  Checks a newly linked account against moderation's flagged words, emails and hashes, as a
  signup's details are.
  """
  alias Flirtual.Connections.Providers
  alias Flirtual.Moderation
  alias Flirtual.Moderation.Screening

  def screen(user_id, type, account) do
    provider = Providers.name!(type)
    display_name = account[:display_name]
    email = account[:email]

    if display_name && display_name != email, do: Screening.check_flags(user_id, display_name)

    if email do
      Screening.check_email_flags(user_id, email)
      Moderation.check_hash(user_id, "email", email)
    end

    Moderation.check_hash(user_id, "#{provider} ID", account.uid)
    if display_name, do: Moderation.check_hash(user_id, "#{provider} username", display_name)

    :ok
  end
end
