defmodule Flirtual.Accounts.ThirdPartySync do
  @moduledoc """
  Keeps the copies of a user that other services hold current: their Listmonk subscriber and,
  while TalkJS runs the chat, their TalkJS user. Both listen for `user_changed`.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    authorizers: [Ash.Policy.Authorizer]

  alias Flirtual.Accounts.Signals.UserChanged

  actions do
    action :sync_listmonk do
      description "Updates each changed user's Listmonk subscriber."
      argument :signals, {:array, :struct}, constraints: [items: [instance_of: UserChanged]]

      run fn input, _context ->
        if Flirtual.Listmonk.configured?(),
          do: input.arguments.signals |> user_ids() |> Flirtual.Listmonk.sync_users()

        :ok
      end
    end

    action :sync_talkjs do
      description "Updates each changed user's TalkJS user."
      argument :signals, {:array, :struct}, constraints: [items: [instance_of: UserChanged]]

      run fn input, _context ->
        if Flirtual.Talkjs.configured?(),
          do: input.arguments.signals |> user_ids() |> Flirtual.Talkjs.sync_users()

        :ok
      end
    end
  end

  policies do
    bypass AshOban.Checks.AshObanInteraction do
      authorize_if always()
    end
  end

  signals_in do
    from Flirtual.Accounts.Signals do
      on :user_changed, :sync_listmonk, batch?: true, delivery: {AshOban.Signals, queue: :default}
      on :user_changed, :sync_talkjs, batch?: true, delivery: {AshOban.Signals, queue: :default}
    end
  end

  defp user_ids(signals), do: signals |> Enum.map(& &1.user_id) |> Enum.uniq()
end
