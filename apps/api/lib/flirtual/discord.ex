defmodule Flirtual.Discord do
  use Flirtual.Logger, :discord
  use Flirtual.Connections.Provider, :discord

  import Flirtual.Utilities

  alias Flirtual.ObanWorkers
  alias Flirtual.Accounts.User
  alias Flirtual.Billing.{Entitlement, RevenueCat}
  alias Flirtual.Media.{Classification, Storage}
  alias Flirtual.Data.{BanReason, Country, DeleteReason, ReportReason, WarnReason}

  @default_color 8_421_504
  @destructive_color 16_711_680
  @warn_color 16_636_429
  @success_color 65_280

  @embed_field_value_limit 1000
  @embed_description_limit 4000

  @scope ~w(identify email)

  def config(key) do
    Application.get_env(:flirtual, Flirtual.Discord)[key]
  end

  def configured?, do: config(:client_id) != nil and config(:client_secret) != nil

  def url(pathname) do
    "https://discord.com/api/" <> pathname
  end

  def webhook_token(name) do
    config(String.to_existing_atom("webhook_#{name}"))
  end

  def webhook(name, body, opts \\ []) when is_atom(name) do
    log(:debug, ["webhook", name], body)

    case webhook_token(name) do
      token when token in [nil, ""] ->
        log(
          :warning,
          ["webhook", name],
          "Skipping webhook delivery due to missing or misconfigured token. If this is unintentional, make sure you have set the `DISCORD_WEBHOOK_#{name |> Atom.to_string() |> String.upcase()}` environment variable."
        )

        :ok

      _token ->
        args =
          %{name: name, body: body}
          |> Map.merge(if(Keyword.get(opts, :wait, false), do: %{wait: true}, else: %{}))
          |> Map.merge(
            case Keyword.get(opts, :suspended_user_id) do
              nil -> %{}
              user_id -> %{suspended_user_id: user_id}
            end
          )

        case args |> ObanWorkers.Discord.new() |> Oban.insert() do
          {:ok, _job} -> :ok
          {:error, reason} -> {:error, reason}
        end
    end
  end

  defp deliver_now(name, body, opts \\ []) do
    case send_webhook(name, body, opts) do
      {:ok, url} ->
        message = {name, url |> String.split("/") |> List.last()}

        case suspend_hashes(Keyword.get(opts, :suspended_user_id), url) do
          :ok ->
            {:ok, message}

          error ->
            delete_webhook_message(message)
            error
        end

      :ok ->
        {:ok, nil}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp suspend_hashes(nil, _url), do: :ok

  defp suspend_hashes(user_id, url),
    do: Flirtual.Moderation.suspend_hashes(user_id, url, authorize?: false)

  def delete_webhook_message(nil), do: :ok

  def delete_webhook_message({name, message_id}) do
    case webhook_token(name) do
      token when token in [nil, ""] ->
        :ok

      token ->
        case webhook_request(:delete, url("webhooks/#{token}/messages/#{message_id}"), nil) do
          {:ok, %Req.Response{status: status}} when status in [204, 404] ->
            :ok

          reason ->
            log(:error, ["webhook", name, "delete"], reason)
            {:error, :upstream}
        end
    end
  end

  def send_webhook(name, body, opts \\ [])

  def send_webhook(name, body, opts) when is_binary(name),
    do: send_webhook(String.to_existing_atom(name), body, opts)

  def send_webhook(name, body, opts) when is_atom(name) do
    case webhook_token(name) do
      token when token in [nil, ""] -> :ok
      token -> deliver_webhook(name, body, token, opts)
    end
  end

  defp deliver_webhook(name, body, token, opts) do
    wait = Keyword.get(opts, :wait, false)
    query = "?with_components=true" <> if(wait, do: "&wait=true", else: "")

    with {:ok, guild_id} <- if(wait, do: webhook_guild_id(name, token), else: {:ok, nil}) do
      case webhook_request(:post, url("webhooks/" <> token <> query), Jason.encode!(body)) do
        {:ok, %Req.Response{status: 204}} ->
          :ok

        {:ok, %Req.Response{status: 200, body: response_body}} when wait ->
          case Jason.decode(response_body) do
            {:ok, %{"id" => message_id, "channel_id" => channel_id}} ->
              {:ok, "https://discord.com/channels/#{guild_id}/#{channel_id}/#{message_id}"}

            _ ->
              :ok
          end

        {:ok, %Req.Response{} = response} ->
          log(:error, ["webhook", name], response)
          {:error, :upstream}

        {:error, reason} ->
          {:error, reason}

        reason ->
          reason
      end
    end
  end

  @webhook_retries 2
  @webhook_max_retry_after :timer.seconds(5)

  defp webhook_request(method, url, body, retries \\ @webhook_retries) do
    [
      method: method,
      url: url,
      body: body,
      headers: [{"content-type", "application/json"}],
      decode_body: false,
      retry: false,
      receive_timeout: :timer.seconds(10),
      finch: [name: Flirtual.Finch]
    ]
    |> Keyword.merge(Application.get_env(:flirtual, :discord_req_options, []))
    |> Req.request()
    |> case do
      {:ok, %Req.Response{status: 429} = response} = result when retries > 0 ->
        case webhook_retry_after(response) do
          delay when delay <= @webhook_max_retry_after ->
            Process.sleep(delay)
            webhook_request(method, url, body, retries - 1)

          _ ->
            result
        end

      result ->
        result
    end
  end

  defp webhook_retry_after(%Req.Response{body: body} = response) do
    case Jason.decode(body) do
      {:ok, %{"retry_after" => seconds}} when is_number(seconds) -> ceil(seconds * 1000)
      _ -> :timer.seconds(retry_after(response))
    end
  end

  defp webhook_guild_id(name, token) do
    key = {__MODULE__, :webhook_guild_id, token}

    case :persistent_term.get(key, nil) do
      nil ->
        [
          url: url("webhooks/" <> token),
          retry: false,
          receive_timeout: :timer.seconds(10),
          finch: [name: Flirtual.Finch]
        ]
        |> Keyword.merge(Application.get_env(:flirtual, :discord_req_options, []))
        |> Req.get()
        |> case do
          {:ok, %Req.Response{status: 200, body: %{"guild_id" => guild_id}}} ->
            :persistent_term.put(key, guild_id)
            {:ok, guild_id}

          {:ok, %Req.Response{} = response} ->
            log(:error, ["webhook", name], response)
            {:error, :upstream}

          {:error, reason} ->
            {:error, reason}
        end

      guild_id ->
        {:ok, guild_id}
    end
  end

  def authorize_url(_, %{prompt: prompt} = options) do
    query = %{
      client_id: config(:client_id),
      redirect_uri: oauth_redirect_url(Map.get(options, :redirect, true)),
      response_type: "code",
      scope: Enum.join(@scope, " "),
      prompt: prompt
    }

    query =
      case options do
        %{state: state} -> Map.put(query, :state, state)
        _ -> query
      end

    query =
      case options do
        %{redirect: :app, code_challenge: challenge} when is_binary(challenge) ->
          query
          |> Map.put(:code_challenge, challenge)
          |> Map.put(:code_challenge_method, "S256")

        %{redirect: :app, state: state} ->
          query
          |> Map.put(:code_challenge, pkce_challenge(pkce_verifier(state)))
          |> Map.put(:code_challenge_method, "S256")

        _ ->
          query
      end

    URI.new("https://discord.com/api/oauth2/authorize?" <> URI.encode_query(query))
  end

  defp oauth_redirect_url(:app), do: app_callback_url()
  defp oauth_redirect_url(redirect), do: redirect_url!(redirect: redirect)

  # Discord requires PKCE on mobile, since the code returns to the app through a
  # custom scheme. The app sends its own challenge and verifier, so an app that
  # intercepts the callback can't redeem the code. Earlier builds get a verifier
  # derived from the state token.
  defp pkce_verifier(state) do
    :crypto.mac(
      :hmac,
      :sha256,
      Application.fetch_env!(:flirtual, FlirtualWeb.Endpoint)[:secret_key_base],
      state
    )
    |> Base.url_encode64(padding: false)
  end

  defp pkce_challenge(verifier) do
    :crypto.hash(:sha256, verifier)
    |> Base.url_encode64(padding: false)
  end

  def exchange_code(code, options \\ [])

  def exchange_code(code, options) when is_binary(code) do
    params = %{
      client_id: config(:client_id),
      client_secret: config(:client_secret),
      grant_type: "authorization_code",
      redirect_uri: oauth_redirect_url(Keyword.get(options, :redirect, true)),
      code: code
    }

    params =
      case {Keyword.get(options, :redirect, true), Keyword.get(options, :code_verifier),
            Keyword.get(options, :state)} do
        {:app, verifier, _} when is_binary(verifier) ->
          Map.put(params, :code_verifier, verifier)

        {:app, _, state} when is_binary(state) ->
          Map.put(params, :code_verifier, pkce_verifier(state))

        _ ->
          params
      end

    with {:ok, %Req.Response{body: body}} <-
           Req.request(
             method: :post,
             url: url("oauth2/token"),
             body: URI.encode_query(params),
             headers: [{"content-type", "application/x-www-form-urlencoded"}],
             decode_body: false,
             retry: false,
             finch: [name: Flirtual.Finch]
           ),
         {:ok, body} <- Jason.decode(body),
         %{"access_token" => access_token, "token_type" => token_type} <- body do
      {:ok,
       %{
         authorization: "#{token_type} #{access_token}",
         access_token: access_token,
         refresh_token: body["refresh_token"],
         scope: Flirtual.Connections.Provider.granted_scope(body["scope"], @scope)
       }}
    else
      %{"error" => "invalid_grant"} ->
        {:error, :invalid_grant}

      %{"error" => _} = body ->
        log(:critical, [:exchange_code], body)
        {:error, :upstream}

      reason ->
        log(:critical, [:exchange_code], reason)
        {:error, :upstream}
    end
  end

  def profile_avatar_url(%{uid: id, avatar: avatar}),
    do: "https://cdn.discordapp.com/avatars/#{id}/#{avatar}.png"

  def profile_url(%{uid: id}), do: "https://discord.com/users/#{id}"

  def tokens(%{access_token: access_token, refresh_token: refresh_token} = authorization),
    do: %{
      access_token: access_token,
      refresh_token: refresh_token,
      scope: authorization[:scope]
    }

  def revoke(%{refresh_token: refresh_token, access_token: access_token}) do
    {token, hint} =
      if is_binary(refresh_token),
        do: {refresh_token, "refresh_token"},
        else: {access_token, "access_token"}

    do_revoke(token, hint)
  end

  defp do_revoke(token, _hint) when not is_binary(token), do: :ok

  defp do_revoke(token, hint) do
    case Req.request(
           method: :post,
           url: url("oauth2/token/revoke"),
           body:
             URI.encode_query(%{
               client_id: config(:client_id),
               client_secret: config(:client_secret),
               token: token,
               token_type_hint: hint
             }),
           headers: [{"content-type", "application/x-www-form-urlencoded"}],
           decode_body: false,
           retry: false,
           finch: [name: Flirtual.Finch]
         ) do
      {:ok, %Req.Response{status: 200}} ->
        :ok

      other ->
        log(:error, [:revoke], other)
        {:error, :upstream}
    end
  end

  def get_profile(%{authorization: authorization}) do
    with {:ok, %Req.Response{body: body}} <-
           Req.request(
             method: :get,
             url: url("users/@me"),
             headers: [{"authorization", authorization}],
             decode_body: false,
             retry: false,
             finch: [name: Flirtual.Finch]
           ),
         {:ok, profile} <- Jason.decode(body),
         %{
           "id" => id,
           "email" => email,
           "verified" => true,
           "username" => username,
           "discriminator" => discriminator,
           "avatar" => avatar
         } <- profile do
      {:ok,
       %{
         uid: id,
         email: email,
         display_name: format_username(username, discriminator),
         avatar: avatar
       }}
    else
      %{"verified" => false} ->
        {:error, :unverified_email}

      reason ->
        log(:critical, [:get_profile], reason)
        {:error, :upstream}
    end
  end

  defp format_username(username, "0"), do: username
  defp format_username(username, discriminator), do: "#{username}##{discriminator}"

  def bot_token?, do: config(:access_token) not in [nil, ""]

  def get_user(id) when is_binary(id) do
    case config(:access_token) do
      token when token in [nil, ""] ->
        {:error, :missing_bot_token}

      token ->
        [
          method: :get,
          url: url("users/" <> id),
          headers: [{"authorization", "Bot " <> token}],
          decode_body: false,
          retry: false,
          finch: [name: Flirtual.Finch]
        ]
        |> Keyword.merge(Application.get_env(:flirtual, :discord_req_options, []))
        |> Req.request()
        |> handle_get_user()
    end
  end

  defp handle_get_user({:ok, %Req.Response{status: 200, body: body}}) do
    case Jason.decode(body) do
      {:ok, %{"id" => id, "username" => username} = user} ->
        {:ok,
         %{
           uid: id,
           display_name: format_username(username, user["discriminator"]),
           avatar: user["avatar"]
         }}

      reason ->
        log(:error, [:get_user], reason)
        {:error, :upstream}
    end
  end

  defp handle_get_user({:ok, %Req.Response{status: 404}}), do: {:error, :not_found}

  defp handle_get_user({:ok, %Req.Response{status: 401}}), do: {:error, :unauthorized}

  defp handle_get_user({:ok, %Req.Response{status: 429} = response}),
    do: {:error, {:rate_limited, retry_after(response)}}

  defp handle_get_user(reason) do
    log(:error, [:get_user], reason)
    {:error, :upstream}
  end

  defp retry_after(%Req.Response{} = response) do
    with [value | _] <- Req.Response.get_header(response, "retry-after"),
         {seconds, _} <- Float.parse(value) do
      ceil(seconds)
    else
      _ -> 5
    end
  end

  def md_display_name(%User{} = user),
    do: md_display_name(user, true)

  def md_display_name(%User{} = user, false),
    do: "#{load(user, [:display_name]).display_name} (#{user.id})"

  def md_display_name(%User{} = user, true),
    do: "[#{md_display_name(user, false)}](#{User.url(user)})"

  def webhook_author(%User{} = user),
    do: %{
      name: md_display_name(user, false),
      url: User.url(user),
      icon_url: avatar_url(user)
    }

  def webhook_author_footer(%User{} = user),
    do: %{
      text: md_display_name(user, false),
      icon_url: avatar_url(user)
    }

  defp load(user, fields), do: Ash.load!(user, fields, lazy?: true, authorize?: false)

  defp avatar_url(user), do: load(user, avatar_url: %{variant: "icon"}).avatar_url

  defp premium?(user), do: load(user, [:premium]).premium

  defp entitlement_link(%User{} = user, chargebee_label, play_label, fallback) do
    entitlement =
      load(user, [:entitlements]).entitlements
      |> Enum.filter(&Entitlement.active?/1)
      |> Enum.find(&(&1.store not in [:promotional, :stripe]))

    case entitlement do
      %Entitlement{store: :chargebee, kind: :subscription, store_id: store_id}
      when is_binary(store_id) ->
        "[#{chargebee_label}](https://#{Application.get_env(:chargebeex, :namespace)}.chargebee.com/d/subscriptions/#{store_id})"

      %Entitlement{store: :play_store} when is_binary(user.revenuecat_id) ->
        "[#{play_label}](#{RevenueCat.customer_url(user.revenuecat_id)})"

      _ ->
        fallback
    end
  end

  # An automatic ban's or unban's event details say what caused it.
  defp autoban_fields(%{"source" => "date_of_birth"}),
    do: [%{name: "Auto-ban", value: "Date of birth", inline: true}]

  defp autoban_fields(%{"source" => "age_range", "age_range" => age_range}),
    do: [
      %{
        name: "Auto-ban",
        value:
          age_range_source(age_range["provider"]) <>
            if(age_range["region"], do: " (#{age_range["region"]})", else: ""),
        inline: true
      },
      %{
        name: "Age range",
        value:
          format_age_range(age_range["age_lower"], age_range["age_upper"]) <>
            if(age_range["declaration"], do: " (#{age_range["declaration"]})", else: ""),
        inline: true
      }
    ]

  defp autoban_fields(_), do: []

  defp age_range_source("apple"), do: "Apple Declared Age Range"
  defp age_range_source("android"), do: "Google Play Age Signals"
  defp age_range_source(_), do: "Platform age range"

  defp format_age_range(nil, nil), do: "Unknown"
  defp format_age_range(lower, nil), do: "#{lower}+"
  defp format_age_range(nil, upper), do: "0–#{upper}"
  defp format_age_range(lower, upper), do: "#{lower}–#{upper}"

  defp unban_fields(%{"source" => "age_verification"} = details),
    do: [
      %{
        name: "Age verification",
        value: age_verification_method(details["method"]),
        inline: true
      }
    ]

  defp unban_fields(_), do: []

  defp age_verification_method(method) when is_binary(method) and method != "",
    do:
      method
      |> String.split("_")
      |> Enum.map_join(" ", &String.capitalize/1)

  defp age_verification_method(_), do: "Yoti"

  defp country_name(code) do
    case Country.get(code) do
      %Country{internal: %{"name" => name}} -> name
      _ -> nil
    end
  end

  def deliver_webhook(:suspended,
        user: %User{} = user,
        moderator: %User{} = moderator,
        reason: %BanReason{} = reason,
        message: message,
        automatic: automatic
      ) do
    deliver_now(
      :moderation_actions,
      %{
        content:
          if(premium?(user),
            do: "<@&458465845887369243>",
            else: ""
          ),
        embeds: [
          %{
            author: webhook_author(user),
            title: "User banned",
            description: truncate(message, @embed_description_limit),
            fields:
              [
                %{
                  name: "Reason",
                  value: reason.name,
                  inline: true
                }
              ] ++
                autoban_fields(automatic) ++
                if(premium?(user),
                  do: [
                    %{
                      name: "Active subscription",
                      value:
                        entitlement_link(
                          user,
                          "Issue refund",
                          "Issue refund",
                          if(Flirtual.Brand.support_origin(),
                            do:
                              "[Send refund reminder](#{Flirtual.Brand.support_origin()}/a/tickets/compose-email)",
                            else: "Send refund reminder"
                          )
                        )
                    }
                  ],
                  else: []
                ),
            color: @destructive_color,
            footer: webhook_author_footer(moderator),
            timestamp: DateTime.to_iso8601(user.banned_at)
          }
        ],
        components: [
          %{
            type: 1,
            components: [
              %{
                type: 2,
                label: "View profile",
                style: 5,
                url: User.url(user)
              }
            ]
          }
        ]
      },
      wait: true,
      suspended_user_id: user.id
    )
  end

  def deliver_webhook(:unsuspended,
        user: %User{} = user,
        moderator: %User{} = moderator,
        automatic: automatic
      ) do
    webhook(:moderation_actions, %{
      embeds: [
        %{
          author: webhook_author(user),
          title: "User unbanned",
          fields: unban_fields(automatic),
          color: @success_color,
          footer: webhook_author_footer(moderator),
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ],
      components: [
        %{
          type: 1,
          components: [
            %{
              type: 2,
              label: "View profile",
              style: 5,
              url: User.url(user)
            }
          ]
        }
      ]
    })
  end

  def deliver_webhook(:indef_shadowbanned,
        user: %User{} = user,
        moderator: %User{} = moderator
      ) do
    webhook(:moderation_actions, %{
      content:
        if(premium?(user),
          do: "<@&458465845887369243>",
          else: ""
        ),
      embeds: [
        %{
          author: webhook_author(user),
          title: "User indefinitely shadowbanned",
          fields:
            if(premium?(user),
              do: [
                %{
                  name: "Active subscription",
                  value:
                    entitlement_link(
                      user,
                      "Cancel subscription",
                      "View in RevenueCat",
                      "Apple subscription - cannot cancel"
                    )
                }
              ],
              else: []
            ),
          color: @destructive_color,
          footer: webhook_author_footer(moderator),
          timestamp: DateTime.to_iso8601(user.indef_shadowbanned_at)
        }
      ],
      components: [
        %{
          type: 1,
          components: [
            %{
              type: 2,
              label: "View profile",
              style: 5,
              url: User.url(user)
            }
          ]
        }
      ]
    })
  end

  def deliver_webhook(:unindef_shadowbanned,
        user: %User{} = user,
        moderator: %User{} = moderator
      ) do
    webhook(:moderation_actions, %{
      embeds: [
        %{
          author: webhook_author(user),
          title: "User unshadowbanned",
          color: @success_color,
          footer: webhook_author_footer(moderator),
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ]
    })
  end

  def deliver_webhook(:warned,
        user: %User{} = user,
        moderator: %User{} = moderator,
        reason: %WarnReason{} = reason,
        message: message,
        shadowbanned: shadowbanned,
        at: warned_at
      ) do
    deliver_now(:moderation_actions, %{
      embeds: [
        %{
          author: webhook_author(user),
          title: "User warned" <> if(shadowbanned, do: " + shadowbanned", else: ""),
          description: truncate(message, @embed_description_limit),
          fields: [
            %{
              name: "Reason",
              value: reason.name,
              inline: true
            }
          ],
          color: @warn_color,
          footer: webhook_author_footer(moderator),
          timestamp: warned_at |> DateTime.to_iso8601()
        }
      ],
      components: [
        %{
          type: 1,
          components: [
            %{
              type: 2,
              label: "View profile",
              style: 5,
              url: User.url(user)
            }
          ]
        }
      ]
    })
  end

  def deliver_webhook(:warn_revoked,
        user: %User{} = user,
        moderator: %User{} = moderator,
        at: warn_revoked_at
      ) do
    webhook(:moderation_actions, %{
      embeds: [
        %{
          author: webhook_author(user),
          title: "Warning revoked",
          color: @success_color,
          footer: webhook_author_footer(moderator),
          timestamp: warn_revoked_at |> DateTime.to_iso8601()
        }
      ]
    })
  end

  def deliver_webhook(:warn_acknowledged,
        user: %User{} = user,
        at: warn_acknowledged_at,
        message: message
      ) do
    webhook(:moderation_acknowledgements, %{
      embeds: [
        %{
          author: webhook_author(user),
          title: "Warning acknowledged",
          description: truncate("Warning: " <> message, @embed_description_limit),
          color: @success_color,
          timestamp: warn_acknowledged_at |> DateTime.to_iso8601()
        }
      ],
      components: [
        %{
          type: 1,
          components: [
            %{
              type: 2,
              label: "View profile",
              style: 5,
              url: User.url(user)
            }
          ]
        }
      ]
    })
  end

  def deliver_webhook(:removed_image,
        user: %User{} = user,
        moderator: %User{} = moderator,
        image_url: image_url
      ) do
    embed = %{
      author: webhook_author(user),
      title: "Image removed",
      color: @destructive_color,
      footer: webhook_author_footer(moderator),
      timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
    }

    embed = if is_binary(image_url), do: Map.put(embed, :image, %{url: image_url}), else: embed

    webhook(:moderation_pics, %{embeds: [embed]})
  end

  def deliver_webhook(:reuploaded_image, user: %User{} = user, image_url: image_url) do
    embed = %{
      author: webhook_author(user),
      title: "Re-uploaded image removed",
      color: @destructive_color,
      footer: %{text: "Automatic"},
      timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
    }

    embed = if is_binary(image_url), do: Map.put(embed, :image, %{url: image_url}), else: embed

    webhook(:moderation_pics, %{embeds: [embed]})
  end

  def deliver_webhook(:reuploaded_illegal_image, user: %User{} = user, key: key) do
    webhook(:moderation_pics, %{
      content: "<@&458465845887369243>",
      embeds: [
        %{
          author: webhook_author(user),
          title: "Re-uploaded illegal image removed",
          fields: [
            %{
              name: "Quarantined",
              value: key || "failed"
            }
          ],
          color: @destructive_color,
          footer: %{text: "Automatic"},
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ]
    })
  end

  def deliver_webhook(:illegal_image,
        user: %User{} = user,
        moderator: %User{} = moderator,
        key: key
      ) do
    webhook(:moderation_pics, %{
      content: "<@&458465845887369243>",
      embeds: [
        %{
          author: webhook_author(user),
          title: "Illegal image removed",
          fields: [
            %{
              name: "Quarantined",
              value: key || "failed"
            }
          ],
          color: @destructive_color,
          footer: webhook_author_footer(moderator),
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ]
    })
  end

  def deliver_webhook(:report, %{user: %User{}, target: %User{}} = report) do
    webhook(:moderation_reports, %{
      embeds: [
        %{
          author: webhook_author(report.target),
          title: "New report",
          fields:
            [
              %{
                name: "Reporter",
                value: md_display_name(report.user),
                inline: true
              },
              %{
                name: "Reason",
                value:
                  with(%ReportReason{name: name} <- ReportReason.get(report.reason_id), do: name),
                inline: true
              },
              if(not is_nil(report.target.auto_shadowbanned_at),
                do: %{
                  name: "Shadowbanned ⚠️",
                  value:
                    "This user has received multiple reports, so they've been removed from matchmaking. Please clear reports to unban if appropriate."
                },
                else: nil
              ),
              if(report.message !== "",
                do: %{
                  name: "Message",
                  value: truncate(report.message, @embed_field_value_limit)
                },
                else: nil
              ),
              if(report.images !== [],
                do: %{
                  name: "Attachments",
                  value:
                    report.images
                    |> Enum.map(fn image ->
                      "[📎 View file](#{Storage.object_url(:uploads, image)})"
                    end)
                    |> truncate_join(@embed_field_value_limit, "\n")
                },
                else: nil
              )
            ]
            |> Enum.filter(&(!!&1)),
          image:
            if(report.images !== [],
              do: %{url: Storage.object_url(:uploads, List.first(report.images))},
              else: nil
            ),
          color: @default_color,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ],
      components: [
        %{
          type: 1,
          components: [
            %{
              type: 2,
              label: "View profile",
              style: 5,
              url: User.url(report.target)
            }
          ]
        }
      ]
    })
  end

  def deliver_webhook(:review_report,
        report: %{target: %User{}} = report,
        moderator: %User{} = moderator,
        was_shadow_banned: was_shadow_banned
      ) do
    webhook(:moderation_reports, %{
      embeds: [
        %{
          author: webhook_author(report.target),
          title: "Report reviewed",
          fields:
            [
              %{
                name: "Moderator",
                value: md_display_name(moderator),
                inline: true
              },
              %{
                name: "Report",
                value:
                  "[View report](#{Application.fetch_env!(:flirtual, :frontend_origin) |> URI.merge("/mod?tab=reports&userId=#{report.user_id}&targetId=#{report.target_id}")})",
                inline: true
              },
              if(was_shadow_banned,
                do: %{
                  name: "No longer shadowbanned ✅",
                  value:
                    "This user has been cleared of all reports, and is now back in matchmaking."
                },
                else: nil
              )
            ]
            |> Enum.filter(&(!!&1)),
          color: @success_color,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ]
    })
  end

  def deliver_webhook(:flagged_keyword, user: %User{} = user, flags: flags) do
    webhook(:moderation_flags, %{
      embeds: [
        %{
          author: webhook_author(user),
          title: "Keyword flagged",
          fields: [
            %{
              name: "Flags",
              value: truncate_join(flags, @embed_field_value_limit, "\n")
            }
          ],
          color: @warn_color,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ],
      components: [
        %{
          type: 1,
          components: [
            %{
              type: 2,
              label: "View profile",
              style: 5,
              url: User.url(user)
            }
          ]
        }
      ]
    })
  end

  def deliver_webhook(:flagged_registered_underage,
        user: %User{} = user,
        previous_born_at: previous_born_at,
        born_at: born_at,
        created_at: created_at
      ) do
    webhook(:moderation_flags, %{
      embeds: [
        %{
          author: webhook_author(user),
          title: "Date of birth flagged (previously underage)",
          fields: [
            %{
              name: "Previous date of birth",
              value: if(previous_born_at, do: Date.to_iso8601(previous_born_at), else: "None"),
              inline: true
            },
            %{
              name: "New date of birth",
              value: Date.to_iso8601(born_at),
              inline: true
            },
            %{
              name: "Registered",
              value: Date.to_iso8601(created_at),
              inline: true
            }
          ],
          color: @warn_color,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ],
      components: [
        %{
          type: 1,
          components: [
            %{
              type: 2,
              label: "View profile",
              style: 5,
              url: User.url(user)
            }
          ]
        }
      ]
    })
  end

  def deliver_webhook(:honeypot, user: %User{} = user) do
    webhook(:moderation_flags, %{
      embeds: [
        %{
          author: webhook_author(user),
          title: "Registration honeypot tripped",
          color: @default_color,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ],
      components: [
        %{
          type: 1,
          components: [
            %{
              type: 2,
              label: "View profile",
              style: 5,
              url: User.url(user)
            }
          ]
        }
      ]
    })
  end

  def deliver_webhook(:flagged_age_range, user: %User{} = user) do
    webhook(:moderation_flags, %{
      embeds: [
        %{
          author: webhook_author(user),
          title: "Age range flagged",
          description: "18–18",
          color: @warn_color,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ],
      components: [
        %{
          type: 1,
          components: [
            %{
              type: 2,
              label: "View profile",
              style: 5,
              url: User.url(user)
            }
          ]
        }
      ]
    })
  end

  def deliver_webhook(:flagged_country, user: %User{} = user, country: country, source: source) do
    webhook(:moderation_flags, %{
      embeds: [
        %{
          author: webhook_author(user),
          title: "Country flagged",
          fields: [
            %{
              name: "Country",
              value:
                country_name(country) ||
                  String.upcase(country),
              inline: true
            },
            %{
              name: "Source",
              value: if(source == "ip", do: "IP address", else: "Profile"),
              inline: true
            }
          ],
          color: @warn_color,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ],
      components: [
        %{
          type: 1,
          components: [
            %{
              type: 2,
              label: "View profile",
              style: 5,
              url: User.url(user)
            }
          ]
        }
      ]
    })
  end

  def deliver_webhook(:flagged_domain, user: %User{} = user, domain: domain) do
    webhook(:moderation_flags, %{
      embeds: [
        %{
          author: webhook_author(user),
          title: "New email domain",
          description: domain,
          color: @default_color,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ],
      components: [
        %{
          type: 1,
          components: [
            %{
              type: 2,
              label: "View profile",
              style: 5,
              url: User.url(user)
            },
            %{
              type: 2,
              label: "Check domain",
              style: 5,
              url: "https://verifymail.io/domain/#{domain}"
            },
            %{
              type: 2,
              label: "Add flag",
              style: 5,
              url:
                Application.fetch_env!(:flirtual, :frontend_origin)
                |> URI.merge("/flags")
                |> URI.to_string()
            }
          ]
        }
      ]
    })
  end

  def deliver_webhook(:flagged_duplicate,
        user: %User{} = user,
        duplicates: duplicates,
        type: type,
        text: text
      ) do
    color =
      cond do
        type === "IP address" or
            duplicates == "Banned user" ->
          @warn_color

        type in ["email", "APNS token", "FCM token", "Discord ID", "device ID"] or
            String.ends_with?(type, "(connection updated)") ->
          @destructive_color

        true ->
          @default_color
      end

    webhook(:moderation_duplicates, %{
      embeds: [
        %{
          author: webhook_author(user),
          title: "Potential duplicate",
          fields: [
            %{
              name: "Duplicates",
              value: truncate_join(duplicates, @embed_field_value_limit, "\n")
            },
            %{
              name: "Flagged #{type}",
              value: text
            }
          ],
          color: color,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ],
      components: [
        %{
          type: 1,
          components: [
            %{
              type: 2,
              label: "View profile",
              style: 5,
              url: User.url(user)
            }
          ]
        }
      ]
    })
  end

  def deliver_webhook(:duplicate_image,
        user: %User{} = user,
        image: %Flirtual.Media.Image{} = image,
        matches: matches,
        duplicates: duplicates,
        distance: distance
      )
      when is_list(matches) do
    color = if distance == 0, do: @destructive_color, else: @warn_color
    image_url = Storage.url(image)
    user_url = User.url(user)

    webhook(:moderation_duplicates, %{
      embeds: [
        %{
          author: webhook_author(user),
          title: "Potential duplicate image",
          url: user_url,
          image: %{
            url: image_url
          },
          fields: [
            %{
              name: "Matching profiles",
              value: truncate_join(duplicates, @embed_field_value_limit, "\n")
            }
          ],
          color: color,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
        | Enum.map(matches, &%{url: user_url, image: %{url: Storage.url(&1)}})
      ],
      components: [
        %{
          type: 1,
          components: [
            %{
              type: 2,
              label: "View profile",
              style: 5,
              url: User.url(user)
            }
            | reverse_image_search_buttons(image_url)
          ]
        }
      ]
    })
  end

  def deliver_webhook(:subscription_transferred,
        from_user: from_user,
        from_revenuecat_id: from_revenuecat_id,
        to_user: to_user,
        to_revenuecat_id: to_revenuecat_id,
        store: store
      ) do
    format_user = fn
      %User{} = user -> "[#{user.id}](#{User.url(user)})"
      _ -> "Not found"
    end

    format_rc = fn
      id when is_binary(id) -> "[#{id}](#{RevenueCat.customer_url(id)})"
      _ -> "Not found"
    end

    webhook(:moderation_duplicates, %{
      embeds: [
        %{
          title: "Subscription transferred",
          fields: [
            %{
              name: "From user",
              value: format_user.(from_user),
              inline: true
            },
            %{
              name: "RC customer",
              value: format_rc.(from_revenuecat_id),
              inline: true
            },
            %{name: "\u200b", value: "\u200b", inline: true},
            %{
              name: "To user",
              value: format_user.(to_user),
              inline: true
            },
            %{
              name: "RC customer",
              value: format_rc.(to_revenuecat_id),
              inline: true
            },
            %{name: "\u200b", value: "\u200b", inline: true},
            %{
              name: "Store",
              value: store
            }
          ],
          color: @destructive_color,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ]
    })
  end

  def deliver_webhook(:flagged_image,
        user: %User{} = user,
        image: %Flirtual.Media.Image{} = image,
        classifications: classifications,
        type: _type
      ) do
    webhook(:moderation_pics, %{
      embeds: [
        %{
          author: webhook_author(user),
          title: "Image auto-flagged",
          image: %{
            url: Storage.url(image)
          },
          fields: [
            %{
              name: "Classifications",
              value:
                Classification.flagged_tags(classifications)
                |> Map.to_list()
                |> Enum.sort(fn {_, v1}, {_, v2} -> v1 >= v2 end)
                |> Enum.map(fn {k, v} ->
                  "``#{k} #{:erlang.float_to_binary(Float.parse(to_string(v)) |> elem(0), decimals: 2)}``"
                end)
                |> truncate_join(@embed_field_value_limit, ", ")
                |> case do
                  "" -> "*none*"
                  value -> value
                end
            }
          ],
          color: @default_color,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ],
      components: [
        %{
          type: 1,
          components: [
            %{
              type: 2,
              label: "View profile",
              style: 5,
              url: User.url(user)
            }
          ]
        }
      ]
    })
  end

  def deliver_webhook(:exit_survey,
        user: %User{} = user,
        reason: %DeleteReason{} = reason,
        comment: comment
      ) do
    user = load(user, preferences: :privacy, profile: :preferences)

    webhook(:admin, %{
      embeds: [
        %{
          title: "New exit survey",
          fields:
            [
              %{
                name: "Reason",
                value: reason.id
              },
              if user.preferences.privacy.analytics do
                [
                  %{
                    name: "Age",
                    value: get_years_since(user.born_at),
                    inline: true
                  },
                  %{
                    name: "Genders",
                    value:
                      user.profile.genders
                      |> Enum.map_join(
                        ", \n",
                        &if &1.simple do
                          "**" <> &1.id <> "**"
                        else
                          &1.id
                        end
                      ),
                    inline: true
                  },
                  %{
                    name: "Looking for",
                    value:
                      user.profile.preferences.genders
                      |> Enum.map_join(", \n", & &1.id),
                    inline: true
                  }
                ]
              else
                []
              end,
              %{
                name: "Comment",
                value: comment || "None"
              }
            ]
            |> List.flatten(),
          color: @default_color,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ]
    })
  end

  def deliver_webhook(:admin_deleted, user: %User{} = user, moderator: %User{} = moderator) do
    webhook(:admin, %{
      content: "<@&458465845887369243>",
      embeds: [
        %{
          title: "Admin deleted user",
          fields: [
            %{
              name: "User",
              value: user.id,
              inline: true
            },
            %{
              name: "Admin",
              value: md_display_name(moderator),
              inline: true
            }
          ],
          color: @destructive_color,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        }
      ]
    })
  end

  defp reverse_image_search_buttons(image_url) do
    encoded = URI.encode_www_form(image_url)

    [
      {"Google", "https://lens.google.com/uploadbyurl?url=#{encoded}"},
      {"Yandex", "https://yandex.com/images/search?url=#{encoded}&rpt=imageview"},
      {"Bing",
       "https://www.bing.com/images/search?q=imgurl:#{encoded}&view=detailv2&iss=sbi&FORM=IRSBIQ"}
    ]
    |> Enum.map(fn {label, url} -> %{type: 2, label: label, style: 5, url: url} end)
  end
end
