defmodule Flirtual.Support.Ticket do
  @moduledoc """
  A support ticket, filed in Freshdesk from the app: by a signed-in user as themselves, or by a
  visitor who passes Turnstile. Ten an hour from each address, and from each user.
  """
  use Ash.Resource,
    domain: Flirtual.Support,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource, AshRateLimiter]

  @hour :timer.hours(1)

  rest do
    type "support_ticket"
  end

  rate_limit do
    backend(Flirtual.RateLimiter)
  end

  actions do
    action :create do
      description "File a ticket. Files up to #{__MODULE__.Filing.max_size_mb()} MB in all."

      argument :name, :string, allow_nil?: false, constraints: [max_length: 100]

      argument :email, :string,
        description: "Where Support answers; a signed-in user's own address replaces it."

      argument :subject, :string, allow_nil?: false, constraints: [max_length: 255]
      argument :description, :string, allow_nil?: false, constraints: [max_length: 10_000]

      argument :group, :atom,
        constraints: [one_of: [:moderation]],
        description: "The team that should answer."

      argument :captcha, :string, description: "A Turnstile token; visitors must send one."

      argument :attachments, {:array, :file},
        default: [],
        constraints: [max_length: 5]

      prepare {AshRateLimiter.Preparation,
               limit: 10, per: @hour, key: &Flirtual.RateLimiter.per_ip/2}

      prepare {AshRateLimiter.Preparation,
               limit: 10, per: @hour, key: &Flirtual.RateLimiter.per_actor/2},
              where: [__MODULE__.SignedIn]

      run __MODULE__.Filing
    end
  end

  policies do
    policy action(:create) do
      authorize_if always()
    end
  end
end
