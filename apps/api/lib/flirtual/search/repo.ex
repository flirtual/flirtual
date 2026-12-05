defmodule Flirtual.Search.Repo do
  @moduledoc "Manticore, over its MySQL protocol, for `Flirtual.Search.Profile`."
  use Ecto.Repo,
    otp_app: :flirtual,
    adapter: AshManticore.Adapter
end
