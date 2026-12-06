defmodule Flirtual.Preparations.EmitAfter do
  @moduledoc """
  Emits a signal once a generic action has run. `payload` is either a list of the action's
  arguments to send, or a `{module, function}` that makes the payload from the input, the
  result and the actor, or returns `nil` to send nothing.

      prepare {EmitAfter,
               signals: Flirtual.Accounts.Signals, signal: :user_changed, payload: [:user_id]}
  """
  use Ash.Resource.Preparation

  @impl true
  def supports(_opts), do: [Ash.ActionInput]

  @impl true
  def prepare(input, opts, context) do
    signals = Keyword.fetch!(opts, :signals)
    signal = Keyword.fetch!(opts, :signal)
    payload = Keyword.fetch!(opts, :payload)

    Ash.ActionInput.after_action(input, fn input, result ->
      case payload(payload, input, result, context.actor) do
        nil ->
          done(input, result)

        payload ->
          with :ok <- Ash.Signals.emit(input, signals, signal, payload), do: done(input, result)
      end
    end)
  end

  # An action without a return type answers `:ok` from its hooks.
  defp done(%{action: %{returns: nil}}, _result), do: :ok
  defp done(_input, result), do: {:ok, result}

  defp payload(names, input, _result, _actor) when is_list(names),
    do: Map.take(input.arguments, names)

  defp payload({module, function}, input, result, actor),
    do: apply(module, function, [input, result, actor])
end
