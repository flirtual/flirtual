defmodule Flirtual.Search do
  @moduledoc """
  Matchmaking's search index in Manticore: each visible user's profile as a
  `Flirtual.Search.Profile` document, kept current by the `user_changed` signal.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain, Ash.Policy.Authorizer]

  alias Flirtual.Search.Profile

  rest do
    routes do
      base_route "/matchmaking", Profile do
        get :explain, route: "/queues/:kind/explain", operation_id: "explainProspects"
        get :document, route: "/documents/:user_id", operation_id: "getSearchDocument"
      end
    end
  end

  resources do
    resource Profile do
      define :list_prospects, action: :prospects, args: [:viewer, :kind]
      define :remove_users, action: :remove, args: [:user_ids]
      define :refresh_like_multiplier, action: :refresh_like_multiplier, args: [:user_id]
    end
  end

  policies do
    policy always() do
      authorize_if Flirtual.Checks.ActorNotBanned
    end
  end

  @doc """
  Fills the index in a job if it's missing or empty. The job creates the table, so a Manticore
  that's down at boot only delays it to the next run.
  """
  def bootstrap do
    # Under `Oban.Testing` the job would run inline, during boot; tests index what they need.
    if Oban.config().testing == :disabled, do: AshOban.schedule(Profile, :reindex_if_empty)
    :ok
  end

  @doc "Whether the index answers and holds anyone."
  def healthy?, do: match?({:ok, [_ | _]}, Profile |> Ash.Query.limit(1) |> Ash.read())
end
