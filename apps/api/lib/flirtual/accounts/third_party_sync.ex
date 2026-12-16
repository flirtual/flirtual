defmodule Flirtual.Accounts.ThirdPartySync do
  @moduledoc """
  Keeps the copies of a user that other services hold current: their Listmonk subscriber and,
  while TalkJS runs the chat, their TalkJS user. Both listen for `user_changed`, and forget the
  user on `user_deleted`; each is retried until the service answers.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    authorizers: [Ash.Policy.Authorizer]

  alias Flirtual.Accounts.Signals.{UserChanged, UserDeleted}
  alias Flirtual.Errors.Failed

  actions do
    action :sync_listmonk do
      description "Updates each changed user's Listmonk subscriber."
      argument :signals, {:array, :struct}, constraints: [items: [instance_of: UserChanged]]

      run fn input, _context ->
        if Flirtual.Listmonk.configured?(),
          do:
            input.arguments.signals |> user_ids() |> Flirtual.Listmonk.sync_users() |> answered(),
          else: :ok
      end
    end

    action :sync_talkjs do
      description "Updates each changed user's TalkJS user."
      argument :signals, {:array, :struct}, constraints: [items: [instance_of: UserChanged]]

      run fn input, _context ->
        if Flirtual.Talkjs.configured?(),
          do: input.arguments.signals |> user_ids() |> Flirtual.Talkjs.sync_users() |> answered(),
          else: :ok
      end
    end

    action :forget_listmonk do
      description "Deletes a deleted user's Listmonk subscriber."
      argument :signal, :struct, allow_nil?: false, constraints: [instance_of: UserDeleted]

      run fn input, _context ->
        if Flirtual.Listmonk.configured?(),
          do: input.arguments.signal |> Flirtual.Listmonk.delete_subscriber() |> answered(),
          else: :ok
      end
    end

    action :forget_talkjs do
      description "Anonymises a deleted user's TalkJS user and deletes their conversations."
      argument :signal, :struct, allow_nil?: false, constraints: [instance_of: UserDeleted]

      run fn input, _context ->
        if Flirtual.Talkjs.configured?(),
          do: input.arguments.signal.user_id |> Flirtual.Talkjs.delete_user() |> answered(),
          else: :ok
      end
    end
  end

  policies do
    policy action([:sync_listmonk, :sync_talkjs]) do
      authorize_if signal_in(Flirtual.Accounts.Signals, :user_changed)
    end

    policy action([:forget_listmonk, :forget_talkjs]) do
      authorize_if signal_in(Flirtual.Accounts.Signals, :user_deleted)
    end
  end

  signals_in do
    from Flirtual.Accounts.Signals do
      on :user_changed, :sync_listmonk, batch?: true, delivery: {AshOban.Signals, queue: :default}
      on :user_changed, :sync_talkjs, batch?: true, delivery: {AshOban.Signals, queue: :default}
      on :user_deleted, :forget_listmonk, delivery: {AshOban.Signals, queue: :default}
      on :user_deleted, :forget_talkjs, delivery: {AshOban.Signals, queue: :default}
    end
  end

  defp answered(:ok), do: :ok
  defp answered({:ok, _}), do: :ok
  defp answered(_), do: {:error, Failed.exception(status: 502, code: :service_unavailable)}

  defp user_ids(signals), do: signals |> Enum.map(& &1.user_id) |> Enum.uniq()
end
