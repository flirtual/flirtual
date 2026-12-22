defmodule FlirtualWeb.ConnectionController do
  use FlirtualWeb, :controller
  use Flirtual.Logger, :connection

  import Plug.Conn
  import Phoenix.Controller
  import Flirtual.Utilities

  alias Flirtual.{Accounts, Jwt, Meta}
  alias Flirtual.Connections.{Grant, Providers}
  alias Flirtual.Errors.InvalidInput
  alias FlirtualWeb.Authentication

  action_fallback(FlirtualWeb.FallbackController)

  # We don't return user-cancellation errors.
  @oauth_cancel_errors ~w(access_denied user_cancelled_authorize)

  # Meta's stateless flow bypasses Providers.fetch/1, so check the flag here.
  def authorize(conn, %{"type" => "meta", "next" => _} = params) do
    if Providers.enabled?(:meta),
      do: authorize_meta(conn, params),
      else: {:error, {:not_found, :provider_not_found, %{type: :meta}}}
  end

  # JSON authorize is only used by the native app: the provider redirects to
  # the app-scheme deep link, resolved by openSecureWindow.
  def authorize(
        conn,
        %{"type" => type, "prompt" => prompt, "next" => next, "json" => json} = params
      )
      when not is_nil(json) do
    type = to_atom(type)

    with {:ok, provider} <- Providers.fetch(type),
         {:ok, state} <-
           generate_oauth_state(
             conn,
             next,
             truthy?(params["notifications"]),
             truthy?(params["signup"])
           ),
         {:ok, authorize_url} <-
           provider.authorize_url(conn, %{
             prompt: prompt,
             redirect: :app,
             state: state,
             code_challenge: params["code_challenge"]
           }) do
      conn
      |> json(%{
        authorize_url: authorize_url |> URI.to_string(),
        redirect_uri: provider.redirect_url!(redirect: :app)
      })
    else
      {:error, :provider_not_found} ->
        {:error, {:not_found, :provider_not_found, %{type: type}}}

      {:error, :not_supported} ->
        {:error, {:bad_request, :authorize_not_supported, %{type: type}}}

      reason ->
        reason
    end
  end

  def authorize(conn, %{"type" => type, "prompt" => prompt, "next" => next} = params) do
    type = to_atom(type)
    nonce = generate_nonce()

    with {:ok, provider} <- Providers.fetch(type),
         {:ok, state} <-
           generate_oauth_state(
             conn,
             next,
             truthy?(params["notifications"]),
             truthy?(params["signup"]),
             nonce
           ),
         {:ok, authorize_url} <- provider.authorize_url(conn, %{prompt: prompt, state: state}) do
      conn
      |> put_session(:oauth_nonce, nonce)
      |> redirect(external: authorize_url |> URI.to_string())
    else
      {:error, :provider_not_found} ->
        {:error, {:not_found, :provider_not_found, %{type: type}}}

      {:error, :not_supported} ->
        {:error, {:bad_request, :authorize_not_supported, %{type: type}}}

      reason ->
        reason
    end
  end

  # Meta carries no state, so we return the signed state to the app, which passes
  # it back to grant itself.
  defp authorize_meta(conn, %{"next" => next, "json" => json} = params)
       when not is_nil(json) do
    with {:ok, state} <-
           generate_oauth_state(
             conn,
             next,
             truthy?(params["notifications"]),
             truthy?(params["signup"])
           ),
         {:ok, authorize_url} <- Meta.authorize_url(conn, %{redirect: :app}) do
      conn
      |> json(%{
        authorize_url: URI.to_string(authorize_url),
        redirect_uri: Meta.redirect_url!(redirect: :app),
        state: state
      })
    end
  end

  # Web opens our endpoint (302 to oculus) and stashes state in the session.
  defp authorize_meta(conn, %{"next" => next} = params) do
    nonce = generate_nonce()

    with {:ok, state} <-
           generate_oauth_state(
             conn,
             next,
             truthy?(params["notifications"]),
             truthy?(params["signup"]),
             nonce
           ),
         {:ok, authorize_url} <- Meta.authorize_url(conn, %{}) do
      conn
      |> put_session(:oauth_nonce, nonce)
      |> put_session(:meta_state, state)
      |> redirect(external: URI.to_string(authorize_url))
    end
  end

  # Query parameters arrive as strings, JSON bodies as booleans.
  defp truthy?(value), do: value in [true, "true", "1"]

  # Generate a signed state token containing user_id, next URL, and newsletter
  # opt-in. This preserves context across OAuth callbacks that don't send
  # cookies (e.g., Apple's form_post).
  defp generate_oauth_state(conn, next, notifications, signup, nonce \\ nil) do
    user_id = if conn.assigns[:session], do: conn.assigns[:session].user_id, else: nil

    %{
      "user_id" => user_id,
      "next" => next,
      "notifications" => if(notifications, do: true),
      "signup" => if(signup, do: true),
      "nonce" => nonce
    }
    |> Map.reject(fn {_, value} -> is_nil(value) end)
    |> then(&Jwt.sign(Jwt.config("oauth-state"), &1))
  end

  # Decode and verify the state token from OAuth callback
  defp verify_oauth_state(state) when is_binary(state) do
    case Joken.verify_and_validate(Jwt.config("oauth-state"), state) do
      {:ok, claims} ->
        {:ok,
         %{
           user_id: claim(claims, "user_id"),
           next: claim(claims, "next"),
           notifications: truthy?(claim(claims, "notifications")),
           signup: truthy?(claim(claims, "signup")),
           nonce: claim(claims, "nonce")
         }}

      error ->
        error
    end
  end

  defp verify_oauth_state(_state), do: {:error, :invalid_state}

  defp claim(claims, key) do
    case claims[key] do
      :null -> nil
      value -> value
    end
  end

  # Where an OAuth error/cancel returns: connection page, /sign-up, or /login.
  defp oauth_next(%{user_id: user_id, next: next}) when not is_nil(user_id), do: next
  defp oauth_next(%{signup: true}), do: "/sign-up"
  defp oauth_next(_), do: nil

  # Live session must match the user the state was minted for (CSRF).
  defp verify_session_user(conn, %{user_id: user_id}) do
    session_user_id = conn.assigns[:session] && conn.assigns[:session].user_id
    if session_user_id in [nil, user_id], do: :ok, else: {:error, :session_mismatch}
  end

  defp generate_nonce, do: Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)

  defp verify_nonce(conn, "app", _, _) do
    if get_req_header(conn, "sec-fetch-mode") == ["navigate"],
      do: {:error, :session_mismatch},
      else: :ok
  end

  defp verify_nonce(_conn, _, %{nonce: nonce}, session_nonce)
       when is_binary(nonce) and is_binary(session_nonce) do
    if Plug.Crypto.secure_compare(nonce, session_nonce),
      do: :ok,
      else: {:error, :session_mismatch}
  end

  defp verify_nonce(_conn, _, _, _), do: {:error, :session_mismatch}

  defp grant_next(conn, redirect_type, next) do
    next = safe_next(next) || safe_next(get_session(conn, :next))

    conn
    |> delete_session(:next)
    |> put_resp_header("access-control-expose-headers", "location")
    |> put_resp_header(
      "location",
      next || URI.to_string(Application.fetch_env!(:flirtual, :frontend_origin))
    )
    |> resp(if(redirect_type == "app", do: 200, else: 303), "")
    |> halt()
  end

  defp grant_error(conn, redirect_type, message, type, connection, next) do
    if type do
      user_id = if connection && connection.user, do: connection.user.id, else: nil

      FlirtualWeb.Authentication.record_login(conn, user_id, nil, type)
    end

    conn
    |> delete_session(:next)
    |> put_resp_header("access-control-expose-headers", "location")
    |> put_resp_header(
      "location",
      grant_origin(conn, next)
      |> URI.append_query("error=" <> to_string(message))
      |> URI.to_string()
    )
    |> resp(if(redirect_type == "app", do: 200, else: 303), "")
    |> halt()
  end

  defp grant_cancel(conn, redirect_type, next) do
    conn
    |> delete_session(:next)
    |> put_resp_header("access-control-expose-headers", "location")
    |> put_resp_header("location", grant_origin(conn, next) |> URI.to_string())
    |> resp(if(redirect_type == "app", do: 200, else: 303), "")
    |> halt()
  end

  defp grant_origin(conn, next) do
    Application.fetch_env!(:flirtual, :frontend_origin)
    |> URI.merge(safe_next(next) || safe_next(get_session(conn, :next)) || error_fallback(conn))
  end

  # Reject redirects to external hosts.
  defp safe_next(next) when is_binary(next) do
    frontend = Application.fetch_env!(:flirtual, :frontend_origin)
    if URI.parse(next).host in [nil, frontend.host], do: next, else: nil
  end

  defp safe_next(_), do: nil

  defp error_fallback(conn) do
    if conn.assigns[:session], do: "/settings/connections", else: "/login"
  end

  defp app_grant_redirect(conn, params) do
    query =
      params
      |> Map.reject(fn {_, value} -> is_nil(value) end)
      |> URI.encode_query()

    redirect_to_app(conn, "apple-login", query, true)
  end

  # Meta appends its response as a URL fragment, which never reaches the server,
  # so the callback serves a page that copies it into a query param and reloads.
  @meta_callback_page """
  <!doctype html>
  <meta name="robots" content="noindex">
  <title>Signing in…</title>
  <script>
  location.replace(location.pathname + "?payload=" + encodeURIComponent(location.hash.slice(1)));
  </script>
  """

  def meta_callback(conn, params) do
    if Providers.enabled?(:meta),
      do: do_meta_callback(conn, params),
      else: {:error, {:not_found, :provider_not_found}}
  end

  def meta_callback_app(conn, params) do
    if Providers.enabled?(:meta),
      do: do_meta_callback_app(conn, params),
      else: {:error, {:not_found, :provider_not_found}}
  end

  # Web: read the state stashed in the session at /authorize, then hand to grant.
  defp do_meta_callback(conn, %{"payload" => payload}) do
    state = get_session(conn, :meta_state)
    conn = delete_session(conn, :meta_state)

    case decode_meta_payload(payload) do
      {:ok, code, org_scoped_id} when is_binary(state) ->
        query = URI.encode_query(%{code: code, org_scoped_id: org_scoped_id, state: state})

        conn
        |> redirect(to: "/v1/connections/grant?type=meta&" <> query)
        |> halt()

      _ ->
        # Valid state, no code = user cancelled; missing state = genuine failure.
        case verify_oauth_state(state) do
          {:ok, state_data} -> grant_cancel(conn, "auto", oauth_next(state_data))
          _ -> grant_error(conn, "auto", :state_mismatch, :meta, nil, nil)
        end
    end
  end

  defp do_meta_callback(conn, _), do: send_meta_bootstrap(conn)

  # App: no session, and the app already holds the state. Forward just the code
  # and org-scoped id to the app scheme; openSecureWindow prefix-matches, so
  # type=meta stays first. With no state to check here, a missing code can only
  # mean the user cancelled.
  defp do_meta_callback_app(conn, %{"payload" => payload}) do
    params =
      case decode_meta_payload(payload) do
        {:ok, code, org_scoped_id} -> [code: code, org_scoped_id: org_scoped_id]
        _ -> [error: "user_cancelled_authorize"]
      end

    redirect_to_app(
      conn,
      "oauth-callback",
      URI.encode_query([type: "meta"] ++ params),
      android?(conn)
    )
  end

  defp do_meta_callback_app(conn, _), do: send_meta_bootstrap(conn)

  defp send_meta_bootstrap(conn) do
    conn
    |> put_resp_content_type("text/html")
    |> send_resp(200, @meta_callback_page)
  end

  def app_callback(conn, %{"type" => type}) do
    case Providers.fetch(to_atom(type)) do
      {:ok, _} ->
        query =
          conn.query_string
          |> URI.decode_query()
          |> Map.delete("type")
          |> then(&[{"type", type} | Enum.to_list(&1)])
          |> URI.encode_query()

        redirect_to_app(conn, "oauth-callback", query, android?(conn))

      {:error, _} ->
        {:error, {:not_found, :provider_not_found, %{type: type}}}
    end
  end

  def app_callback(_conn, _), do: {:error, {:not_found, :provider_not_found}}

  defp redirect_to_app(conn, host, query, android) do
    scheme = Application.fetch_env!(:flirtual, :app_scheme)

    url =
      if android,
        do: "intent://#{host}?#{query}#Intent;scheme=#{scheme};end",
        else: "#{scheme}://#{host}?#{query}"

    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("referrer-policy", "no-referrer")
    |> redirect(external: url)
    |> halt()
  end

  defp android?(conn) do
    conn |> get_req_header("user-agent") |> Enum.any?(&String.contains?(&1, "Android"))
  end

  defp decode_meta_payload(payload) when is_binary(payload) do
    with {:ok, json} <- decode_base64(payload),
         {:ok, %{"code" => code} = fields} when is_binary(code) <- Jason.decode(json),
         org_scoped_id = fields["org-scoped_id"] || fields["org_scoped_id"],
         true <- is_binary(org_scoped_id) do
      {:ok, code, org_scoped_id}
    else
      _ -> :error
    end
  end

  defp decode_meta_payload(_), do: :error

  defp decode_base64(value) do
    case Base.decode64(value, padding: false) do
      {:ok, decoded} -> {:ok, decoded}
      :error -> Base.url_decode64(value, padding: false)
    end
  end

  # Native Android flow - Apple form_posts the authorization code here; exchange
  # it and send the tokens back to the app via deep link, where the SocialLogin
  # plugin resolves them and the app then calls the JSON grant with the id_token.
  # Android must be specified in the type instead of a separate query parameter
  # because the plugin embeds the redirect in the authorize URL without encoding
  # and drops extra &params.
  def grant(conn, %{"type" => "apple_android", "code" => code} = params) do
    if Providers.enabled?(:apple) do
      apple_android_grant(conn, code, params["state"])
    else
      app_grant_redirect(conn, %{success: false, state: params["state"]})
    end
  end

  # The user cancelled or Apple returned an error
  def grant(conn, %{"type" => "apple_android"} = params) do
    app_grant_redirect(conn, %{success: false, state: params["state"]})
  end

  def grant(%{method: "POST"} = conn, params) do
    query =
      params
      |> Map.take(~w(type code state error))
      |> URI.encode_query()

    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("referrer-policy", "no-referrer")
    |> put_status(:see_other)
    |> redirect(to: "/v1/connections/grant?" <> query)
    |> halt()
  end

  # OAuth redirect flow - provider returned an error or the user cancelled
  def grant(conn, %{"error" => error} = params) do
    error_next =
      case verify_oauth_state(params["state"]) do
        {:ok, state_data} -> oauth_next(state_data)
        _ -> nil
      end

    if error in @oauth_cancel_errors do
      grant_cancel(conn, "auto", error_next)
    else
      grant_error(conn, "auto", error, nil, nil, error_next)
    end
  end

  # OAuth redirect flow - exchange code for tokens
  def grant(conn, %{"type" => type, "code" => code} = params) do
    type = to_atom(type)
    redirect_type = params["redirect"] || "auto"
    session_nonce = get_session(conn, :oauth_nonce)
    conn = delete_session(conn, :oauth_nonce)

    case verify_oauth_state(params["state"]) do
      {:ok, state_data} ->
        # Errors return to where the flow began: connection page, /sign-up, or /login.
        error_next =
          cond do
            state_data.user_id -> state_data.next
            state_data.signup -> "/sign-up"
            true -> nil
          end

        # `redirect=app` grants are fetch calls from the native app: the token
        # exchange's redirect_uri must match the app-scheme deep link used at
        # authorization, and the response is a 200 whose location header the
        # app reads itself (a 303 would make fetch follow it).
        with :ok <- verify_session_user(conn, state_data),
             :ok <- verify_nonce(conn, redirect_type, state_data, session_nonce),
             {:ok, provider} <- Providers.fetch(type),
             {:ok, authorization} <-
               provider.exchange_code(code,
                 redirect: if(redirect_type == "app", do: :app, else: true),
                 state: params["state"],
                 code_verifier: params["code_verifier"],
                 org_scoped_id: params["org_scoped_id"]
               ),
             {:ok, profile} <- provider.get_profile(authorization) do
          profile = Map.merge(profile, provider.tokens(authorization))

          # Try session first, fall back to user_id from state
          user =
            cond do
              conn.assigns[:user] ->
                conn.assigns[:user]

              state_data.user_id ->
                Accounts.get_actor!(state_data.user_id)

              true ->
                nil
            end

          handle_grant(conn, user, profile, type,
            redirect_type: redirect_type,
            next: state_data.next,
            notifications: state_data.notifications,
            register: state_data.signup,
            error_next: error_next
          )
        else
          {:error, :unverified_email} ->
            grant_error(conn, redirect_type, :connection_verify_email, nil, nil, error_next)

          {:error, :provider_not_found} ->
            grant_error(conn, redirect_type, :provider_not_found, nil, nil, error_next)

          {:error, :not_supported} ->
            grant_error(conn, redirect_type, :authorize_not_supported, nil, nil, error_next)

          {:error, :invalid_grant} ->
            grant_error(conn, redirect_type, :invalid_grant, type, nil, error_next)

          {:error, :upstream} ->
            grant_error(conn, redirect_type, :upstream_error, type, nil, error_next)

          {:error, {status, message}} when is_atom(status) and is_binary(message) ->
            grant_error(conn, redirect_type, message, type, nil, error_next)

          {:error, :session_mismatch} ->
            grant_error(conn, redirect_type, :state_mismatch, type, nil, error_next)

          reason ->
            log(:error, [:grant], reason: reason)
            grant_error(conn, redirect_type, :internal_server_error, type, nil, error_next)
        end

      _ ->
        grant_error(conn, redirect_type, :state_mismatch, type, nil, nil)
    end
  end

  defp apple_android_grant(conn, code, state) do
    case Flirtual.Apple.exchange_code(code, platform: :android) do
      {:ok, tokens} ->
        app_grant_redirect(conn, %{
          success: true,
          id_token: tokens.id_token,
          access_token: tokens.access_token,
          refresh_token: tokens.refresh_token,
          state: state
        })

      {:error, reason} ->
        log(:error, [:grant, :apple_android], reason: reason)
        app_grant_redirect(conn, %{success: false, state: state})
    end
  end

  # Where the redirect flow lands once the provider has vouched for an account.
  defp handle_grant(conn, user, profile, type, options) do
    redirect_type = options[:redirect_type]

    case Grant.resolve(user, profile, type,
           signup: options[:register],
           notifications: options[:notifications]
         ) do
      {:ok, status} when status in [:linked, :already_linked] ->
        grant_next(conn, redirect_type, options[:next])

      {:ok, {:signed_in, user}} ->
        conn = Authentication.sign_in(conn, user.id, method: type)
        grant_next(conn, redirect_type, options[:next])

      # New users go directly to onboarding; logins keep their `next`.
      {:ok, {:signed_up, user}} ->
        conn = Authentication.sign_in(conn, user.id, method: type)
        grant_next(conn, redirect_type, onboarding_url())

      {:error, :connection_no_account} ->
        grant_error(conn, redirect_type, :connection_no_account, type, nil, options[:error_next])

      {:error, {:refused, reason, connection}} ->
        grant_error(conn, redirect_type, reason, type, connection, options[:next])

      {:error, {:sign_up, reason}} ->
        grant_error(conn, redirect_type, sign_up_error(reason), type, nil, options[:error_next])
    end
  end

  defp onboarding_url do
    Application.fetch_env!(:flirtual, :frontend_origin)
    |> URI.merge("/onboarding/1")
    |> URI.to_string()
  end

  defp sign_up_error(%Ash.Error.Invalid{errors: errors} = error) do
    Enum.find_value(errors, fn
      %InvalidInput{field: :email, code: code}
      when code in [:email_domain_blocked, :email_in_use] ->
        code

      %Ash.Error.Changes.Required{field: :email} ->
        :connection_missing_email

      _ ->
        nil
    end) || sign_up_error({:unexpected, error})
  end

  defp sign_up_error(reason) do
    log(:error, [:grant, :register], reason: reason)
    :registration_failed
  end
end
