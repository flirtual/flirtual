defmodule Flirtual.Matchmaking.LikesAndPasses.Reset do
  @moduledoc """
  Forgets the actor's passes, or their likes nobody returned, so those people can come up again,
  then refills their queues. Answers how many were forgotten.
  """
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.Matchmaking
  alias Flirtual.Matchmaking.LikesAndPasses

  @impl true
  def run(_input, opts, %{actor: user}) do
    query =
      case Keyword.fetch!(opts, :type) do
        :pass ->
          Ash.Query.filter(LikesAndPasses, profile_id == ^user.id and type == :pass)

        :like ->
          Ash.Query.filter(
            LikesAndPasses,
            profile_id == ^user.id and type == :like and
              not exists(
                LikesAndPasses,
                profile_id == parent(target_id) and target_id == parent(profile_id) and
                  type == :like
              )
          )
      end

    %Ash.BulkResult{records: records} =
      Ash.bulk_destroy!(query, :destroy, %{},
        strategy: :atomic,
        authorize?: false,
        return_records?: true,
        select: [:profile_id]
      )

    Enum.each(Matchmaking.kinds(), &Matchmaking.enqueue_compute(user.id, &1))
    {:ok, length(records)}
  end
end
