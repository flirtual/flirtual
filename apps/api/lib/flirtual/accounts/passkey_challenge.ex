defmodule Flirtual.Accounts.PasskeyChallenge do
  @moduledoc """
  A WebAuthn challenge carried by the client between asking for options and answering them, as
  a signed token instead of server state. The token names its ceremony, and for registration
  the user it was issued to; it works once, for 5 minutes.
  """
  alias AshAuthentication.{Info, Jwt, TokenResource}
  alias AshAuthentication.Strategy.WebAuthn
  alias Flirtual.Accounts.User
  alias Flirtual.Errors.InvalidInput

  @lifetime {5, :minutes}
  @purpose "passkey_challenge"

  @doc """
  A new challenge for `ceremony` (`:registration` for a user, `:authentication` for anyone),
  with its token.
  """
  def issue(ceremony, user_id \\ nil) do
    challenge = fresh(ceremony)

    claims = %{
      "ceremony" => to_string(ceremony),
      "challenge" => Base.url_encode64(challenge.bytes, padding: false),
      "user" => user_id
    }

    with {:ok, token, _claims} <-
           Jwt.token_for_resource(
             User,
             claims,
             [purpose: @purpose, token_lifetime: @lifetime],
             %{}
           ),
         do: {:ok, challenge, token}
  end

  @doc """
  The challenge a token carries, if it was issued for `ceremony` (and `user_id`, for
  registration) and hasn't been used; using it spends it. Refused as invalid input on
  `challenge`.
  """
  def redeem(token, ceremony, user_id \\ nil) do
    expected = to_string(ceremony)

    with {:ok, %{"purpose" => @purpose, "ceremony" => ^expected, "user" => ^user_id} = claims, _} <-
           Jwt.verify(token, User),
         {:ok, bytes} <- Base.url_decode64(claims["challenge"], padding: false),
         :ok <- spend(token) do
      {:ok, %{fresh(ceremony) | bytes: bytes}}
    else
      _ -> {:error, InvalidInput.exception(field: :challenge, code: :passkey_challenge_expired)}
    end
  end

  def strategy, do: Info.strategy!(User, :passkey)

  defp spend(token) do
    TokenResource.revoke(Info.authentication_tokens_token_resource!(User), token,
      store_all_tokens?: true
    )
  end

  # A challenge with the strategy's settings, which Wax checks besides the bytes; a redeemed
  # one takes the bytes the token carries.
  defp fresh(:registration) do
    {:ok, challenge} = WebAuthn.Actions.registration_challenge(strategy(), nil)
    challenge
  end

  defp fresh(:authentication) do
    {:ok, challenge} = WebAuthn.Actions.authentication_challenge(strategy(), [], nil)
    challenge
  end
end
