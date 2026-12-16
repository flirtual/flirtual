defmodule Flirtual.Chat.Writer do
  @moduledoc """
  The chat's write limits, per person and kind of write, and the errors chat actions refuse
  with. Whether an account may write at all is the message policy's.
  """
  alias Flirtual.Chat.Error
  alias Flirtual.Accounts.User

  @limits %{send: {10_000, 20}, action: {10_000, 60}}

  @doc "Spends one of the actor's writes of this kind (`:send` or `:action`), or refuses once none are left."
  def spend(%User{id: user_id}, kind) do
    {window, limit} = Map.fetch!(@limits, kind)

    case ExRated.check_rate("chat_#{kind}:#{user_id}", window, limit) do
      {:ok, _} -> :ok
      {:error, _} -> error(:rate_limited)
    end
  end

  @doc "`:ok` while someone has writes of this kind left, without spending one."
  def remaining(kind, user_id) do
    {window, limit} = Map.fetch!(@limits, kind)

    case ExRated.inspect_bucket("chat_#{kind}:#{user_id}", window, limit) do
      {_, 0, _, _, _} -> error(:rate_limited)
      _ -> :ok
    end
  end

  def error(reason), do: {:error, Error.exception(reason: reason)}
end
