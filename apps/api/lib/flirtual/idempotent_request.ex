defmodule Flirtual.IdempotentRequest do
  use Flirtual.Schema, primary_key: false

  import Ecto.Query

  alias Flirtual.{IdempotentRequest, Repo}

  @primary_key {:key, :binary, autogenerate: false}

  schema "idempotent_requests" do
    field(:fingerprint, :binary)
    field(:status, :integer)
    field(:content_type, :string)
    field(:body, :binary)

    timestamps(updated_at: false)
  end

  @ttl_seconds 60 * 60
  @abandoned_seconds 60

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
