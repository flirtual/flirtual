defmodule Flirtual.IdempotentRequest do
  @moduledoc """
  A write's response, kept for an hour under its `idempotency-key` so `FlirtualWeb.Idempotency`
  can replay it to a retry instead of running the write twice. Its table is `UNLOGGED`, which
  AshPostgres can't declare, so its migration is written by hand.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  import Ecto.Query

  alias Flirtual.{IdempotentRequest, Repo}

  postgres do
    table "idempotent_requests"
    repo Flirtual.Repo
    migrate? false
  end

  policies do
    policy always() do
      description "nobody: only `FlirtualWeb.Idempotency`, past policies"
      forbid_if always()
    end
  end

  attributes do
    attribute :key, :binary, primary_key?: true, allow_nil?: false
    attribute :fingerprint, :binary, allow_nil?: false
    attribute :status, :integer
    attribute :content_type, :string
    attribute :body, :binary
    create_timestamp :created_at, type: :utc_datetime
  end

  @ttl_seconds 60 * 60
  # Must be longer than the 2 minutes the frontend retries an account deletion for.
  @abandoned_seconds 180

  def claim(key, fingerprint) do
    now = DateTime.utc_now(:second)

    case Repo.insert_all(
           IdempotentRequest,
           [%{key: key, fingerprint: fingerprint, created_at: now}],
           on_conflict: :nothing
         ) do
      {1, _} -> :claimed
      {0, _} -> existing(key, fingerprint, now)
    end
  end

  defp existing(key, fingerprint, now) do
    case Repo.get(IdempotentRequest, key) do
      nil ->
        claim(key, fingerprint)

      %IdempotentRequest{fingerprint: other} when other != fingerprint ->
        {:error, :reused}

      %IdempotentRequest{status: nil, created_at: created_at} ->
        if DateTime.diff(now, created_at) >= @abandoned_seconds and
             take_over(key, created_at, now),
           do: :claimed,
           else: {:error, :in_progress}

      %IdempotentRequest{body: nil} ->
        {:error, :completed}

      %IdempotentRequest{} = request ->
        {:replay, request}
    end
  end

  defp take_over(key, created_at, now) do
    {count, _} =
      IdempotentRequest
      |> where(key: ^key, created_at: ^created_at)
      |> where([request], is_nil(request.status))
      |> Repo.update_all(set: [created_at: now])

    count == 1
  end

  def store(key, response) do
    IdempotentRequest |> where(key: ^key) |> Repo.update_all(set: response)
    :ok
  end

  def prune do
    cutoff = DateTime.add(DateTime.utc_now(), -@ttl_seconds)

    IdempotentRequest |> where([request], request.created_at < ^cutoff) |> Repo.delete_all()
    :ok
  end
end
