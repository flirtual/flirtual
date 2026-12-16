defmodule AshRest.Audience do
  @moduledoc """
  Who may see a field, read from its field policies, for documentation. Each policy's
  `description` is used when it has one, otherwise its checks are described.
  """

  alias Ash.Policy.{Check, FieldPolicy, Info}

  @doc "Who passes the field's policies, or nil when everyone does."
  @spec describe(Ash.Resource.t(), atom()) :: String.t() | nil
  def describe(resource, field) do
    policies = Info.field_policies_for_field(resource, field) || []

    unless Enum.all?(policies, &everyone?/1) do
      Enum.map_join(policies, "; and ", fn %FieldPolicy{} = policy ->
        policy.description ||
          Enum.map_join(
            policy.policies,
            ", ",
            &"#{&1.type} #{Check.describe(&1.check_module, &1.check_opts)}"
          )
      end)
    end
  end

  defp everyone?(%FieldPolicy{policies: checks}) do
    Enum.any?(checks, fn check ->
      check.type == :authorize_if and check.check_module == Ash.Policy.Check.Static and
        check.check_opts[:result] == true
    end)
  end
end
