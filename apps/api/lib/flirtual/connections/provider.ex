defmodule Flirtual.Connections.Provider do
  @moduledoc """
  What every provider module (`use Flirtual.Connections.Provider, :discord`) answers, with
  defaults for what a provider doesn't support.
  """

  # Prefer the scopes reported by the provider as granted, falling back to the
  # requested scopes (e.g. Apple does not report granted scopes).
  def granted_scope(scope, _requested) when is_binary(scope),
    do: String.split(scope, " ", trim: true)

  def granted_scope(_scope, requested), do: requested

  defmacro __using__(name) when is_atom(name) do
    quote do
      @provider_name unquote(name)
      @before_compile Flirtual.Connections.Provider
    end
  end

  defmacro __using__(_) do
    raise "Provider name must be an atom"
  end

  defmacro __before_compile__(env) do
    quote generated: true do
      unquote(default_configured(env.module))

      def profile_avatar_url(_), do: nil
      def profile_url(_), do: nil

      def authorize_url(_, _) do
        {:error, :not_supported}
      end

      def redirect_url(options \\ []) do
        case Keyword.get(options, :redirect, true) do
          :app ->
            {
              :ok,
              Application.fetch_env!(:flirtual, :app_scheme) <>
                "://oauth-callback?" <> URI.encode_query(%{type: @provider_name})
            }

          _ ->
            {
              :ok,
              Application.get_env(:flirtual, :origin)
              |> URI.merge("/v1/connections/grant?" <> URI.encode_query(%{type: @provider_name}))
            }
        end
      end

      def redirect_url!(options \\ []) do
        {:ok, url} = redirect_url(options)
        url
      end

      def app_callback_url do
        Application.get_env(:flirtual, :origin)
        |> URI.merge("/v1/connections/callback/app?" <> URI.encode_query(%{type: @provider_name}))
        |> URI.to_string()
      end

      def exchange_code(_, _) do
        {:error, :not_supported}
      end

      def get_profile(_), do: {:error, :not_supported}

      def tokens(_), do: %{access_token: nil, refresh_token: nil}

      def revoke(_), do: :ok
    end
  end

  # A provider without credentials of its own, like VRChat, is never configured for login.
  defp default_configured(module) do
    unless Module.defines?(module, {:configured?, 0}) do
      quote do: def(configured?, do: false)
    end
  end
end
