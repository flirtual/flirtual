defmodule Flirtual.Chat.SocketToken do
  @moduledoc """
  The token `/chat` connects with: the user and the session it was issued to, valid for an hour
  and only while that session lasts.
  """
  alias Flirtual.Accounts.Sessions
  alias Flirtual.User.Session

  @salt "chat"
  @max_age 60 * 60

  def max_age, do: @max_age

  def sign(%Session{id: session_id, user_id: user_id}),
    do: Phoenix.Token.sign(FlirtualWeb.Endpoint, @salt, {user_id, session_id})

  @doc "The user a token was issued to, while its session lasts."
  def verify(token) do
    with {:ok, {user_id, session_id}} <-
           Phoenix.Token.verify(FlirtualWeb.Endpoint, @salt, token, max_age: @max_age),
         true <- Sessions.active?(session_id, user_id) do
      {:ok, user_id}
    else
      _ -> :error
    end
  end
end
