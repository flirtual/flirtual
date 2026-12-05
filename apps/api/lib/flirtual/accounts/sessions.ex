defmodule Flirtual.Accounts.Sessions do
  @moduledoc """
  Signed-in sessions: AshAuthentication tokens of purpose `user`, each stored and named by its
  `jti`, kept in the `session` cookie under `"user_token"`. A token is signed to expire a year
  after its session began; its stored row expires 45 days after the session was last used,
  and slides forward while it is.

  An admin acting as someone holds a token for that user with their own id as its `sudoer`
  claim; stopping swaps it for a token of their own.

  Until the `/v1` controllers are gone, a session also reaches them as the
  `Flirtual.User.Session` struct they were written for (`to_legacy/2`), built from the token
  and never saved. Cookies from before tokens still name a `sessions` row; `from_legacy/1`
  starts a token session from one.
  """
  require Ash.Query
  import Ash.Expr, only: [expr: 1]

  alias AshAuthentication.{Jwt, TokenResource}
  alias Flirtual.Accounts.{Token, User}
  alias Flirtual.User.Session, as: LegacySession

  @idle 45 * 24 * 60 * 60
  @lifetime 365 * 24 * 60 * 60

  # Sliding at most once an hour: the write is skipped while the expiry is that fresh.
  @slide_after 60 * 60

  @doc "Starts a session for the user, as `sudoer_id` acting as them when given."
  def start(user_id, options \\ []) do
    claims = if sudoer_id = options[:sudoer_id], do: %{"sudoer" => sudoer_id}, else: %{}
    lifetime = Keyword.get(options, :lifetime, @lifetime)

    with {:ok, user} <- Ash.get(User, user_id, authorize?: false),
         {:ok, token, claims} <-
           Jwt.token_for_user(user, claims, token_lifetime: {lifetime, :seconds}),
         :ok <- slide(claims, force?: true) do
      {:ok, token, claims}
    end
  end

  @doc """
  Starts a session in place of a cookie's pre-token session, while that one hasn't expired.
  The old row stays: the watch may replay the old cookie, and converts it again.
  """
  def from_legacy(encoded_token) do
    with {:ok, raw} <- Base.url_decode64(encoded_token, padding: false),
         %LegacySession{} = legacy <- LegacySession.get(token: LegacySession.encode_token(raw)) do
      ends_at = DateTime.add(legacy.created_at, @lifetime)

      start(legacy.user_id,
        sudoer_id: legacy.sudoer_id,
        lifetime: DateTime.diff(ends_at, DateTime.utc_now())
      )
    else
      _ -> :error
    end
  end

  @doc """
  The user a session token signs in, and its claims, while that session lasts: its signature
  and expiry hold, and it is stored, unrevoked and in use.
  """
  def authenticate(token) do
    with {:ok, %{"sub" => subject, "jti" => jti} = claims, User} <- Jwt.verify(token, User),
         {:ok, user_id} <- user_id(subject),
         true <- active?(jti, user_id) do
      {:ok, user_id, claims}
    else
      _ -> :error
    end
  end

  @doc "Moves an active session's stored expiry 45 days on, never past the token's own."
  def slide(%{"jti" => jti, "exp" => exp}, options \\ []) do
    expires_at =
      [DateTime.add(DateTime.utc_now(), @idle), DateTime.from_unix!(exp)]
      |> Enum.min(DateTime)
      |> DateTime.truncate(:second)

    stale =
      if options[:force?],
        do: expr(true),
        else: expr(expires_at < ^DateTime.add(expires_at, -@slide_after))

    Token
    |> Ash.Query.filter(jti == ^jti and purpose == "user" and ^stale)
    |> Ash.bulk_update!(:slide, %{expires_at: expires_at}, authorize?: false, strategy: :atomic)

    :ok
  end

  @doc "Ends the session a token names."
  def finish(token), do: TokenResource.revoke(Token, token, store_all_tokens?: true)

  @doc "Ends every session of the user's but the one named, and every pre-token session."
  def finish_others(user_id, except_jti \\ nil) do
    subject = subject(user_id)

    Token
    |> Ash.Query.filter(subject == ^subject and purpose == "user" and expires_at > now())
    |> Ash.read!(authorize?: false)
    |> Enum.reject(&(&1.jti == except_jti))
    |> Enum.each(&revoke_jti!(&1.jti, subject))

    LegacySession.delete(user_id: user_id)
    Flirtual.Chat.disconnect(user_id)
    :ok
  end

  @doc "Ends the session named, while it lasts, and gives its user's id."
  def take(jti) when is_binary(jti) do
    with {:ok, %Token{subject: subject}} <- active(jti),
         {:ok, user_id} <- user_id(subject) do
      revoke_jti!(jti, subject)
      {:ok, user_id}
    else
      _ -> :error
    end
  end

  @doc "Whether the session named still lasts, and is the user's."
  def active?(jti, user_id) when is_binary(jti) and is_binary(user_id) do
    subject = subject(user_id)

    Token
    |> Ash.Query.filter(
      jti == ^jti and subject == ^subject and purpose == "user" and expires_at > now()
    )
    |> Ash.exists?(authorize?: false)
  end

  @doc "A session as the `/v1` controllers know it, for the user its claims name."
  def to_legacy(%{"jti" => jti, "iat" => iat} = claims, %Flirtual.User{} = user) do
    started_at = DateTime.from_unix!(iat)

    %LegacySession{
      id: jti,
      user_id: user.id,
      user: user,
      sudoer_id: claims["sudoer"],
      created_at: started_at,
      updated_at: started_at
    }
  end

  defp revoke_jti!(jti, subject) do
    :ok = TokenResource.Actions.revoke_jti(Token, jti, subject, store_all_tokens?: true)
  end

  defp active(jti) do
    Token
    |> Ash.Query.filter(jti == ^jti and purpose == "user" and expires_at > now())
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, %Token{} = token} -> {:ok, token}
      _ -> :error
    end
  end

  defp subject(user_id), do: AshAuthentication.user_to_subject(%User{id: user_id})

  defp user_id(subject) do
    with %URI{path: "user", query: query} when is_binary(query) <- URI.parse(subject),
         %{"id" => user_id} <- URI.decode_query(query),
         do: {:ok, user_id},
         else: (_ -> :error)
  end
end
