defmodule Flirtual.Connections.NativeToken do
  @moduledoc """
  The account a native sign-in SDK's id token vouches for, as `Flirtual.Connections.Grant`
  takes it. Apple's comes with a one-time authorization code, exchanged here for the refresh
  token that revoking it later needs. Only Apple and Google sign in natively.
  """
  require Logger

  alias Flirtual.Connections.Providers
  alias Flirtual.Errors.Failed

  @doc "The account, or the error to answer with: a refused token is the client's to retry."
  def verify(type, id_token, authorization_code) do
    with {:ok, _provider} <- provider(type),
         {:ok, account} <- verified(type, id_token, authorization_code) do
      {:ok, account}
    else
      {:error, reason} when reason in [:invalid_token, :token_expired] ->
        {:error, Failed.exception(status: 401, code: reason)}

      {:error, :unverified_email} ->
        {:error, Failed.exception(status: 400, code: :connection_verify_email)}

      {:error, %_{} = error} ->
        {:error, error}

      {:error, :upstream} ->
        {:error, Failed.exception(status: 502, code: :upstream_error)}

      {:error, reason} when is_atom(reason) ->
        Logger.warning("#{type} id token refused: #{reason}")
        {:error, Failed.exception(status: 401, code: :invalid_token)}
    end
  end

  @doc "Whether `error`, from `verify/3`, is a token that didn't pass, worth logging as a failed login."
  def refused?(%Failed{code: code}), do: code in [:invalid_token, :token_expired]
  def refused?(_error), do: false

  defp provider(type) do
    case Providers.fetch(type) do
      {:ok, provider} -> {:ok, provider}
      {:error, _} -> {:error, Failed.exception(status: 404, code: :provider_not_found)}
    end
  end

  defp verified(:apple, id_token, authorization_code) do
    with {:ok, claims} <- Flirtual.Apple.verify_native_token(id_token) do
      tokens =
        case Flirtual.Apple.exchange_native_code(authorization_code) do
          {:ok, tokens} -> tokens
          _ -> %{access_token: nil, refresh_token: nil}
        end

      # Apple gives no name, so the email stands in for one.
      {:ok,
       Map.merge(
         %{
           uid: claims["sub"],
           email: claims["email"],
           display_name: claims["email"],
           avatar: nil
         },
         tokens
       )}
    end
  end

  defp verified(:google, id_token, _authorization_code) do
    with {:ok, claims} <- Flirtual.Google.verify_native_token(id_token),
         do: {:ok, Flirtual.Google.profile(claims)}
  end
end
