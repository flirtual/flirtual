defmodule Flirtual.Accounts.SessionTransfer do
  @moduledoc """
  A token that carries a session over to another origin (the session transfer worker's,
  redeemed at `/v1/session/transfer/:token`), as a signed token instead of a row: it names the
  session, and works once, for a minute.
  """
  alias AshAuthentication.{Info, Jwt, TokenResource}
  alias Flirtual.Accounts.User

  @lifetime {1, :minutes}
  @purpose "session_transfer"

  @doc "A new token for the session `session_id` names."
  def issue(session_id) when is_binary(session_id) do
    with {:ok, token, _claims} <-
           Jwt.token_for_resource(
             User,
             %{"session" => session_id},
             [purpose: @purpose, token_lifetime: @lifetime],
             %{}
           ),
         do: {:ok, token}
  end

  @doc "The id of the session a token carries, if it hasn't expired or been used; using it spends it."
  def redeem(token) when is_binary(token) do
    with {:ok, %{"purpose" => @purpose, "session" => session_id}, _} <- Jwt.verify(token, User),
         :ok <-
           TokenResource.revoke(Info.authentication_tokens_token_resource!(User), token,
             store_all_tokens?: true
           ) do
      {:ok, session_id}
    else
      _ -> :error
    end
  end
end
