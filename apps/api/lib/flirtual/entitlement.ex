defmodule Flirtual.Entitlement do
  use Flirtual.Schema
  use Flirtual.Policy.Target, policy: Flirtual.Entitlement.Policy

  alias Flirtual.{Entitlement, User}
  alias Flirtual.Data.Plan

  @kinds [:subscription, :one_time, :consumable]
  @stores [:app_store, :play_store, :chargebee, :stripe, :promotional]

  schema "entitlements" do
    belongs_to(:user, User)
    # A plan's id in packages/data's `plans.json`.
    field(:plan_id, :string)

    field(:active, :string, virtual: true)

    field(:kind, Ecto.Enum, values: @kinds)
    field(:store, Ecto.Enum, values: @stores)

    field(:store_id, :string)

    field(:entitled_until, :utc_datetime)
    field(:renews, :boolean)
    field(:renewal_pending, :boolean)
    field(:quantity, :integer)
    field(:reconciled_at, :utc_datetime)

    timestamps()
  end

  def default_assoc, do: []

  def plan(%Entitlement{plan_id: plan_id}) when is_binary(plan_id), do: Plan.get(plan_id)
  def plan(_), do: nil
end

defimpl Jason.Encoder, for: Flirtual.Entitlement do
  def encode(value, opts) do
    Jason.Encode.map(
      value
      |> Map.take([
        :id,
        :kind,
        :store,
        :active,
        :entitled_until,
        :renews,
        :renewal_pending,
        :quantity,
        :updated_at,
        :created_at
      ])
      |> Map.put(:plan, value |> Flirtual.Entitlement.plan() |> plan())
      |> Map.filter(fn {_, value} -> value !== nil end),
      opts
    )
  end

  defp plan(nil), do: nil
  defp plan(plan), do: FlirtualWeb.DataJSON.entry(plan, nil)
end

defmodule Flirtual.Entitlement.Policy do
  use Flirtual.Policy

  alias Flirtual.Entitlement

  def authorize(:read, _, _), do: false
  def authorize(_, _, _), do: false

  def transform(:active, _, %Entitlement{} = entitlement),
    do: Flirtual.Billing.Entitlement.active?(entitlement)
end
