defmodule Flirtual.PoliciesTest do
  @moduledoc """
  Every action answers to a policy of its own resource. Each domain's ban gate
  (`Flirtual.Checks.ActorNotBanned`) is itself a policy that applies to everything, so an
  action no resource policy names isn't refused, as Ash refuses one no policy applies to: the
  gate alone authorizes it for anyone not banned, signed in or not.
  """
  use ExUnit.Case, async: true

  alias Ash.Policy.Check.{Action, ActionType, Static}

  # Whether a policy's conditions name the action, as far as they can be told without a request:
  # `:dynamic` for a condition only a request decides.
  defp names?(policy, action) do
    results =
      Enum.map(List.wrap(policy.condition), fn
        {Action, options} -> action.name in List.wrap(options[:action])
        {ActionType, options} -> action.type in List.wrap(options[:type])
        {Static, options} -> options[:result]
        _ -> :dynamic
      end)

    cond do
      false in results -> false
      :dynamic in results -> :dynamic
      true -> true
    end
  end

  # Bug: an action added without a policy, which the ban gate then opens to every request.
  test "every action is named by a policy of its own resource" do
    unnamed =
      for domain <- Application.fetch_env!(:flirtual, :ash_domains),
          resource <- Ash.Domain.Info.resources(domain),
          Ash.Policy.Authorizer in Ash.Resource.Info.authorizers(resource),
          policies = Enum.reject(Ash.Policy.Info.policies(nil, resource), & &1.bypass?),
          action <- Ash.Resource.Info.actions(resource),
          not Enum.any?(policies, &(names?(&1, action) in [true, :dynamic])),
          do: "#{inspect(resource)}.#{action.name}"

    assert unnamed == []
  end
end
