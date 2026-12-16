defmodule Flirtual.Test.SignalReaction do
  @moduledoc "Records each `user_changed` signal it receives through AshOban, with its actor."
  use Ash.Resource, domain: Flirtual.Test, data_layer: Ash.DataLayer.Ets

  # Each test process sees only what it recorded, so signals other tests emit don't leak in.
  ets do
    private? true
  end

  actions do
    defaults [:read]

    create :create do
      accept [:user_id]
      change set_attribute(:actor_id, actor(:id))
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :user_id, :string, allow_nil?: false, public?: true
    attribute :actor_id, :string, public?: true
  end

  signals_in do
    from Flirtual.Accounts.Signals do
      on :user_changed, :record, action: :create, delivery: {AshOban.Signals, queue: :default}
    end
  end
end
