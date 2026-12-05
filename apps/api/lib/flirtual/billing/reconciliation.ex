defmodule Flirtual.Billing.Reconciliation do
  @moduledoc """
  Decides what a reconcile writes, from a user's entitlements and what the stores report, without
  touching either. Webhooks only say that something changed; the stores are authoritative, so
  their rows, one per store and kind, replace ours. Promotional grants, consumables, old Stripe
  purchases and rows from a store that wasn't asked are never touched.
  """

  @typedoc "What a store reports, in the shape of an entitlement."
  @type row :: %{
          required(:kind) => :subscription | :one_time,
          required(:store) => atom(),
          required(:plan_id) => String.t(),
          required(:entitled_until) => DateTime.t() | nil,
          required(:renews) => boolean() | nil,
          required(:renewal_pending) => boolean() | nil,
          required(:store_id) => String.t() | nil
        }

  @type write :: {:create, map()} | {:update, struct(), map()}

  @type plan ::
          :fresher
          | %{writes: [write()], premium: :started | :ended | :unchanged}

  @doc """
  The writes that bring `entitlements` in line with `reported`, read at `reconciled_at` from
  `stores`, and whether Premium started or ended with them. `:fresher` when a reconcile that read
  the stores later has already written.
  """
  @spec plan([struct()], [atom()], [row()], DateTime.t()) :: plan()
  def plan(entitlements, stores, reported, reconciled_at) do
    if Enum.any?(entitlements, &fresher?(&1, reconciled_at)),
      do: :fresher,
      else: writes(entitlements, stores, reported, reconciled_at)
  end

  defp fresher?(%{reconciled_at: nil}, _), do: false
  defp fresher?(%{reconciled_at: at}, reconciled_at), do: DateTime.after?(at, reconciled_at)

  defp writes(entitlements, stores, reported, reconciled_at) do
    {provider_rows, untouched} =
      Enum.split_with(entitlements, &(&1.store in stores and store_managed?(&1)))

    reported = Map.new(reported, &{{&1.store, &1.kind}, &1})

    updates =
      Enum.map(provider_rows, fn row ->
        case Map.fetch(reported, {row.store, row.kind}) do
          {:ok, attrs} -> {:update, row, changes(attrs, reconciled_at)}
          :error -> {:update, row, ended(row, reconciled_at)}
        end
      end)

    creates =
      reported
      |> Map.drop(Enum.map(provider_rows, &{&1.store, &1.kind}))
      |> Map.values()
      |> Enum.map(&{:create, changes(&1, reconciled_at)})

    after_rows =
      untouched ++
        Enum.map(updates, fn {:update, row, changes} -> Map.merge(row, changes) end) ++
        Enum.map(creates, fn {:create, changes} -> changes end)

    %{
      writes: updates ++ creates,
      premium: premium(entitlements, after_rows, reconciled_at)
    }
  end

  defp store_managed?(row),
    do: row.store not in [:promotional, :stripe] and row.kind != :consumable

  # A row the store no longer reports ends now, if it hadn't already.
  defp ended(row, reconciled_at) do
    if active?(row, reconciled_at),
      do: %{
        entitled_until: reconciled_at,
        renews: false,
        renewal_pending: false,
        reconciled_at: reconciled_at
      },
      else: %{reconciled_at: reconciled_at}
  end

  defp changes(attrs, reconciled_at) do
    attrs
    |> Map.take([:kind, :store, :plan_id, :renews, :renewal_pending, :store_id])
    |> Map.merge(%{
      entitled_until: attrs.entitled_until && DateTime.truncate(attrs.entitled_until, :second),
      reconciled_at: reconciled_at
    })
  end

  # Premium-only settings reset whenever a reconcile leaves the user without Premium, unless a
  # renewal is still pending.
  defp premium(before_rows, after_rows, now) do
    cond do
      not premium?(before_rows, now) and premium?(after_rows, now) ->
        :started

      not premium?(after_rows, now) and not Enum.any?(after_rows, &Map.get(&1, :renewal_pending)) ->
        :ended

      true ->
        :unchanged
    end
  end

  defp premium?(rows, now),
    do: Enum.any?(rows, &(active?(&1, now) and premium_plan?(&1.plan_id)))

  defp premium_plan?(plan_id),
    do: match?(%Flirtual.Data.Plan{product: "premium"}, Flirtual.Data.Plan.get(plan_id))

  defp active?(%{kind: :consumable}, _now), do: false
  defp active?(%{entitled_until: nil}, _now), do: true
  defp active?(%{entitled_until: until}, now), do: DateTime.after?(until, now)
end
