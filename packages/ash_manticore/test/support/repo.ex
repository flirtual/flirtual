defmodule AshManticore.Test.Repo do
  use Ecto.Repo, otp_app: :ash_manticore, adapter: AshManticore.Adapter
end
