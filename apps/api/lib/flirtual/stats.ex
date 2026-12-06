defmodule Flirtual.Stats do
  @moduledoc "The analytics job's stats, from its bucket (`Flirtual.Stats.Bucket`), for admins."
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain]

  alias Flirtual.Stats.Stat

  rest do
    routes do
      base_route "/stats", Stat do
        get :index, route: "/", operation_id: "listStats"
        get :series, route: "/:name", operation_id: "getStat"
      end
    end
  end

  resources do
    resource Stat
  end
end
