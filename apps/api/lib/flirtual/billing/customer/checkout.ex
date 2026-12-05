defmodule Flirtual.Billing.Customer.Checkout do
  @moduledoc """
  Opens Chargebee's hosted checkout or portal for the actor, creating their Chargebee customer
  first if they have none.
  """
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.Billing.{Chargebee, Customer, Entitlement, Errors}
  alias Flirtual.Data.Plan

  def hosted_page_fields do
    [
      id: [type: :string, allow_nil?: false],
      type: [type: :string, allow_nil?: false],
      url: [type: :string, allow_nil?: false],
      state: [type: :string, allow_nil?: false],
      embed: [type: :boolean, allow_nil?: false],
      created_at: [type: :integer, allow_nil?: false],
      expires_at: [type: :integer, allow_nil?: false],
      object: [type: :string, allow_nil?: false]
    ]
  end

  def portal_session_fields do
    [
      id: [type: :string, allow_nil?: false],
      token: [type: :string, allow_nil?: false],
      access_url: [type: :string, allow_nil?: false],
      status: [type: :string, allow_nil?: false],
      customer_id: [type: :string, allow_nil?: false],
      redirect_url: [type: :string],
      created_at: [type: :integer, allow_nil?: false],
      expires_at: [type: :integer, allow_nil?: false],
      object: [type: :string, allow_nil?: false]
    ]
  end

  @impl true
  def run(input, options, %{actor: actor}) do
    customer = Ash.get!(Customer, actor.id, load: [:preferences], authorize?: false)

    if options[:portal] do
      with {:ok, customer} <- ensure_chargebee_customer(customer),
           do: Chargebee.portal_session(customer)
    else
      with {:ok, plan} <- purchasable(customer, Plan.get(input.arguments.plan_id)),
           {:ok, customer} <- ensure_chargebee_customer(customer),
           do: Chargebee.checkout(customer, plan, live_subscription(customer))
    end
  end

  defp purchasable(_customer, plan) when not is_struct(plan, Plan) or not plan.purchasable,
    do: {:error, Errors.PlanNotAvailable.exception([])}

  defp purchasable(customer, _plan)
       when not is_nil(customer.payments_banned_at) or not is_nil(customer.indef_shadowbanned_at),
       do: {:error, Errors.PaymentsBanned.exception([])}

  defp purchasable(_customer, plan), do: {:ok, plan}

  # A live Chargebee subscription changes plan in place rather than adding a second one.
  defp live_subscription(customer) do
    Entitlement
    |> Ash.Query.filter(
      user_id == ^customer.id and store == :chargebee and kind == :subscription and active and
        not is_nil(store_id)
    )
    |> Ash.read_one!(authorize?: false)
    |> case do
      %Entitlement{store_id: store_id} -> store_id
      nil -> nil
    end
  end

  defp ensure_chargebee_customer(%Customer{chargebee_id: nil} = customer) do
    with {:ok, chargebee_id} <- Chargebee.create_customer(customer) do
      Ash.update(customer, %{chargebee_id: chargebee_id},
        action: :set_chargebee_id,
        authorize?: false
      )
    end
  end

  defp ensure_chargebee_customer(customer), do: {:ok, customer}
end
