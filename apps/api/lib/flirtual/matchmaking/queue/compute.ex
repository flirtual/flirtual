defmodule Flirtual.Matchmaking.Queue.Compute do
  @moduledoc """
  Refills a queue from the search index, keeping the next few people and the undo anchor where
  they are. Date Mode tops up with fallback when too few people fit every filter.
  """
  use Ash.Resource.ManualUpdate

  require Ash.Query

  alias Flirtual.{Accounts, Matchmaking, Repo, Search}
  alias Flirtual.Accounts.User
  alias Flirtual.Matchmaking.{Prospect, Queue}

  # Prospects kept across recomputes, as `Queue.Current` reads ahead.
  @foresight 3

  @size 31

  # A filter change while searching starts the search again, this many times.
  @attempts 3

  @impl true
  def update(changeset, _opts, _context) do
    %Queue{profile_id: user_id, kind: kind} = changeset.data

    if Matchmaking.kind?(kind) do
      # Pickiness is reweighed with each recompute.
      :ok = Search.refresh_like_multiplier(user_id)
      compute(changeset.data, @attempts)
    else
      {:ok, changeset.data}
    end
  end

  # The user is read again on every attempt, and after the snapshot: a filter change since then
  # either is in what we read or makes the write stale.
  defp compute(%Queue{profile_id: user_id, kind: kind} = queue, attempts) do
    snapshot = Matchmaking.queue(user_id, kind).filters_updated_at

    with {:ok, %User{} = user} <-
           Accounts.get_user(user_id,
             load: Matchmaking.Query.load(),
             not_found_error?: false,
             authorize?: false
           ),
         true <- searchable?(user, kind) do
      case fill(user, kind, snapshot) do
        {:error, :stale_filters} when attempts > 1 -> compute(queue, attempts - 1)
        other -> other
      end
    else
      _ -> {:ok, queue}
    end
  end

  # Signup saves the profile before asking whom they want to meet, and without an answer Date
  # Mode would queue everyone. Saving the answer computes the queue.
  defp searchable?(%User{profile: %{preferences: %{genders: []}}}, :love), do: false
  defp searchable?(_user, _kind), do: true

  defp fill(user, kind, snapshot) do
    protected =
      Enum.uniq_by(
        Matchmaking.uncompleted(user.id, kind, @foresight) ++
          List.wrap(Matchmaking.last_completed(user.id, kind)),
        & &1.target_id
      )

    exclude_ids = Enum.map(protected, & &1.target_id)

    with {:ok, primary} <- search(user, kind, exclude_ids, false, @size),
         {:ok, fallback} <- search_fallback(user, kind, exclude_ids, primary) do
      write(user, kind, protected, primary, fallback, snapshot)
    end
  end

  # No fallback in Homie Mode: an incomplete result means the pool is simply drained.
  defp search_fallback(_user, :friend, _exclude_ids, _primary), do: {:ok, []}

  defp search_fallback(user, kind, exclude_ids, primary) do
    case @size - length(primary) do
      missing when missing > 0 ->
        search(user, kind, exclude_ids ++ Enum.map(primary, & &1.uid), true, missing)

      _ ->
        {:ok, []}
    end
  end

  defp search(user, kind, exclude_ids, fallback, size) do
    with {:ok, documents} <-
           Search.list_prospects(user, kind, %{
             fallback: fallback,
             exclude_ids: exclude_ids,
             size: size
           }) do
      {:ok, visible(documents)}
    end
  end

  # The index may lag Postgres; never queue someone who isn't visible now.
  defp visible(documents) do
    ids = Enum.map(documents, & &1.uid)

    visible =
      User
      |> Ash.Query.filter(id in ^ids and status == :visible)
      |> Ash.Query.select([:id])
      |> Ash.read!(authorize?: false)
      |> MapSet.new(& &1.id)

    Enum.filter(documents, &MapSet.member?(visible, &1.uid))
  end

  defp write(user, kind, protected, primary, fallback, snapshot) do
    start =
      protected
      |> Enum.filter(&is_nil(&1.completed_at))
      |> Enum.map(& &1.position)
      |> Enum.max(fn -> -1 end)
      |> Kernel.+(1)

    rows =
      (Enum.map(primary, &{&1, false}) ++ Enum.map(fallback, &{&1, true}))
      |> Enum.with_index(start)
      |> Enum.map(fn {{document, fallback?}, position} ->
        %{
          profile_id: user.id,
          target_id: document.uid,
          kind: kind,
          position: position,
          score: document.score * 1.0,
          fallback: fallback?
        }
      end)

    Repo.transaction(fn ->
      queue = Matchmaking.open_queue!(user.id, kind)

      # Filters changed while we were searching.
      if queue.filters_updated_at != snapshot, do: Repo.rollback(:stale_filters)

      Prospect
      |> Ash.Query.filter(
        profile_id == ^user.id and kind == ^kind and id not in ^Enum.map(protected, & &1.id)
      )
      |> Ash.bulk_destroy!(:destroy, %{}, strategy: :atomic, authorize?: false)

      %Ash.BulkResult{status: :success} =
        Ash.bulk_create(rows, Prospect, :enqueue, authorize?: false, return_errors?: true)

      now = DateTime.utc_now()

      Ash.update!(
        queue,
        %{
          computed_at: now,
          fallback_active: fallback != [] or Enum.any?(protected, & &1.fallback),
          # Nobody new: the pool is drained.
          exhausted_at: if(rows == [], do: now)
        },
        action: :set,
        authorize?: false
      )
    end)
  end
end
