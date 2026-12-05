defmodule Flirtual.Media do
  @moduledoc "Profile images, their variants and their classification, as Ash resources."
  use Ash.Domain, otp_app: :flirtual, backwards_compatible_interface?: false

  resources do
    resource Flirtual.Media.Image
  end
end
