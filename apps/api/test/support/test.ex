defmodule Flirtual.Test do
  @moduledoc "Resources that only tests use."
  use Ash.Domain, validate_config_inclusion?: false, backwards_compatible_interface?: false

  resources do
    resource Flirtual.Test.SignalReaction
  end
end
