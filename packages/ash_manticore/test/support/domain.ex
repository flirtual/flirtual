defmodule AshManticore.Test.Domain do
  use Ash.Domain, validate_config_inclusion?: false

  resources do
    resource AshManticore.Test.Profile
  end
end
