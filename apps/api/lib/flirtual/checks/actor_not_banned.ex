defmodule Flirtual.Checks.ActorNotBanned do
  @moduledoc """
  The gate every domain but the public ones puts before its resources' own policies: a banned
  user is refused with `Flirtual.Moderation.Errors.AccountBanned`, which the app answers by
  showing the ban, unless the action is one of `allow_banned`, as `{resource, action}`.
  Everyone else passes to the resources' policies, as do AshOban's jobs, which run as whoever
  started them and must still finish after a ban.
  """
  use Ash.Policy.Check

  alias Flirtual.Moderation.Errors.AccountBanned
  alias Flirtual.User

  @impl true
  def type, do: :simple

  @impl true
  def describe(_options), do: "actor is not banned"

  @impl true
  def init(options), do: {:ok, Keyword.put_new(options, :allow_banned, [])}

  @impl true
  def strict_check(%User{banned_at: banned_at}, authorizer, options) when not is_nil(banned_at) do
    if job?(authorizer) or {authorizer.resource, authorizer.action.name} in options[:allow_banned],
      do: {:ok, true},
      else: {:error, AccountBanned.exception([])}
  end

  def strict_check(_actor, _authorizer, _options), do: {:ok, true}

  defp job?(%{subject: %{context: %{private: %{ash_oban?: true}}}}), do: true
  defp job?(_authorizer), do: false
end
