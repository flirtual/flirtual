defmodule Flirtual.Accounts.Sessions do
  @moduledoc """
  Signed-in sessions: AshAuthentication tokens of purpose `user`, each stored and named by its
  `jti`, kept in the `session` cookie under `"user_token"`. A token is signed to expire a year
  after its session began; its stored row expires 45 days after the session was last used,
  and slides forward while it is.

  An admin acting as someone holds a token for that user with their own id as its `sudoer`
  claim; stopping swaps it for a token of their own.

  Cookies from before tokens still name a `sessions` row; `from_legacy/1` starts a token
  session from one.
  """
  require Ash.Query
  import Ash.Expr, only: [expr: 1]

  alias AshAuthentication.{Jwt, TokenResource}
  alias Flirtual.Accounts
  alias Flirtual.Accounts.{LegacySession, Token, User}

  @idle 45 * 24 * 60 * 60
  @legacy_grace 60 * 60
  @lifetime 365 * 24 * 60 * 60

  # Sliding at most once an hour: the write is skipped while the expiry is that fresh.
  @slide_after 60 * 60

  @doc """
  Starts a session for the user: as `sudoer_id` acting as them, when given; signed in with a
  leaked password, when `leaked_password` says so, which the session tells them.
  """
  def start(user_id, options \\ []) do
    claims =
      %{
        "sudoer" => options[:sudoer_id],
        "leaked_password" => if(options[:leaked_password], do: true)
      }
      |> Map.reject(fn {_claim, value} -> is_nil(value) end)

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
  The old session then lasts one more hour, for requests already sent with its cookie and for
  the watchOS app until the iOS app hands it the new one.
  """
  def from_legacy(encoded_token) do
    with {:ok, raw} <- Base.url_decode64(encoded_token, padding: false),
         # Raises when it can't be looked up: an error would drop the cookie, signing them out.
         %LegacySession{} = legacy <- Accounts.get_legacy_session!(raw, authorize?: false) do
      ends_at = DateTime.add(legacy.created_at, @lifetime)

      with {:ok, _token, _claims} = started <-
             start(legacy.user_id,
               sudoer_id: legacy.sudoer_id,
               lifetime: DateTime.diff(ends_at, DateTime.utc_now())
             ) do
        Ash.update!(legacy, %{grace: @legacy_grace}, action: :converted, authorize?: false)
        started
      end
    else
      _ -> :error
    end
  end

  @doc """
  The user a session token signs in, and its claims, while that session lasts: its signature
  and expiry hold, and it is stored, unrevoked and in use. Raises when the database can't say:
  `Jwt.verify/2` would call the token revoked, and the app would show them signed out.
  """
  def authenticate(token) do
    with {:ok, %{"sub" => subject, "jti" => jti} = claims, User} <-
           Jwt.verify_reporting_check_errors(token, User),
         {:ok, user_id} <- Token.user_id(subject),
         true <- active?(jti, user_id) do
      {:ok, user_id, claims}
    else
      {:error, error} -> raise Ash.Error.to_error_class(error)
      _ -> :error
    end
  end

  @doc """
  Moves an active session's stored expiry 45 days on, never past the token's own, and records
  the IP address and platform it's used from. Fills in its start time and sign-in method if
  they're missing.
  """
  def slide(%{"jti" => jti, "exp" => exp}, options \\ []) do
    ends_at = DateTime.from_unix!(exp)
    origin = options[:origin] || %{}

    expires_at =
      [DateTime.add(DateTime.utc_now(), @idle), ends_at]
      |> Enum.min(DateTime)
      |> DateTime.truncate(:second)

    due =
      if options[:force?],
        do: expr(true),
        else: due(expires_at, origin[:ip], origin[:platform])

    %Ash.BulkResult{records: records} =
      Token
      |> Ash.Query.filter(jti == ^jti and purpose == "user" and ^due)
      |> Ash.bulk_update!(
        :slide,
        %{
          expires_at: expires_at,
          signed_in_at: DateTime.add(ends_at, -@lifetime),
          ip_address: origin[:ip],
          platform: origin[:platform]
        },
        authorize?: false,
        strategy: :atomic,
        return_records?: true
      )

    Enum.each(records, &recover_method/1)
    :ok
  end

  defp due(expires_at, ip, platform) do
    [
      expr(expires_at < ^DateTime.add(expires_at, -@slide_after)),
      expr(is_nil(signed_in_at)),
      if(ip, do: expr(is_nil(ip_address) or ip_address != ^ip)),
      if(platform, do: expr(is_nil(platform) or platform != ^platform))
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.reduce(&expr(^&2 or ^&1))
  end

  defp recover_method(%Token{method: nil, user_id: user_id, signed_in_at: %DateTime{}} = token)
       when is_binary(user_id) do
    case Accounts.get_legacy_session_began_at(user_id, token.signed_in_at, authorize?: false) do
      {:ok, %LegacySession{method: method}} when is_binary(method) ->
        Ash.update!(token, %{method: method},
          action: :record_method,
          authorize?: false
        )

      _ ->
        :ok
    end
  end

  defp recover_method(_token), do: :ok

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

    LegacySession
    |> Ash.Query.for_read(:of_user, %{user_id: user_id})
    |> Ash.bulk_destroy!(:destroy, %{}, strategy: :atomic, authorize?: false)

    Flirtual.Chat.disconnect(user_id)
    :ok
  end

  @doc "Ends the session named, while it lasts, and gives its user's id."
  def take(jti) when is_binary(jti) do
    with {:ok, %Token{subject: subject}} <- active(jti),
         {:ok, user_id} <- Token.user_id(subject) do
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
end
