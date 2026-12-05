defmodule AshShortUUID.Test.Domain do
  @moduledoc false
  use Ash.Domain, validate_config_inclusion?: false

  resources do
    resource AshShortUUID.Test.Post
  end
end

defmodule AshShortUUID.Test.Post do
  @moduledoc false
  use Ash.Resource,
    domain: AshShortUUID.Test.Domain,
    data_layer: Ash.DataLayer.Ets

  ets do
    private? true
  end

  attributes do
    uuid_primary_key :id, type: AshShortUUID

    attribute :user_id, AshShortUUID,
      constraints: [ecto_type: AshShortUUID.Test.PrefixedID],
      public?: true
  end

  actions do
    defaults [:read, create: [:user_id]]
  end
end
