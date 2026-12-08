defmodule Flirtual.ObanWorkers.PruneIdempotency do
  use Oban.Worker, unique: [period: 60 * 5]

  @impl Oban.Worker
  def perform(%Oban.Job{}), do: Flirtual.IdempotentRequest.prune()
end
