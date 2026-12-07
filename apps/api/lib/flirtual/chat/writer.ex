defmodule Flirtual.Chat.Writer do
  @moduledoc """
  What every write in the chat checks of the person making it, beyond reaching the
  conversation: an account that may write, within its rate limit.
  """
  alias Flirtual.Chat.Error
  alias Flirtual.Accounts.User

  @limits %{send: {10_000, 20}, action: {10_000, 60}}

  @doc "`:ok`, or why the actor may not make a write of this kind (`:send` or `:action`) now."
  def check(%User{} = actor, kind) do
    with :ok <- account(actor), do: rate_limit(kind, actor.id)
  end

  defp account(%User{banned_at: banned_at}) when not is_nil(banned_at),
    do: error(:account_banned)

  defp account(%User{deactivated_at: deactivated_at}) when not is_nil(deactivated_at),
    do: error(:account_deactivated)

  defp account(%User{moderator_message: message}) when not is_nil(message),
    do: error(:warning_unacknowledged)

  defp account(%User{}), do: :ok

  @doc "`:ok` while someone has writes of this kind left, without spending one."
  def remaining(kind, user_id) do
    {window, limit} = Map.fetch!(@limits, kind)

    case ExRated.inspect_bucket("chat_#{kind}:#{user_id}", window, limit) do
      {_, 0, _, _, _} -> error(:rate_limited)
      _ -> :ok
    end
  end

  defp rate_limit(kind, user_id) do
    {window, limit} = Map.fetch!(@limits, kind)

    case ExRated.check_rate("chat_#{kind}:#{user_id}", window, limit) do
      {:ok, _} -> :ok
      {:error, _} -> error(:rate_limited)
    end
  end

  def error(reason), do: {:error, Error.exception(reason: reason)}
end
