defmodule Flirtual.ObanWorkers do
  alias Flirtual.ObanWorkers.{
    Chargebee,
    Listmonk,
    Talkjs
  }

  alias Flirtual.Matchmaking
  alias Flirtual.User

  @sync_unique [period: :infinity, states: [:available, :scheduled]]

  def update_user(
        user_ids,
        workers \\ [:chargebee, :compute_queue, :listmonk, :search_index, :talkjs]
      )

  def update_user(%User{id: user_id}, workers) do
    update_user(user_id, workers)
  end

  def update_user([], _workers), do: {:ok, 0}

  def update_user(user_ids, workers) do
    args =
      case user_ids do
        user_id when is_binary(user_id) -> %{"user_id" => user_id}
        user_ids when is_list(user_ids) -> %{"user_ids" => user_ids}
      end

    enabled_workers = Application.get_env(:flirtual, Flirtual.ObanWorkers)[:enabled_workers]

    results =
      workers
      |> Enum.filter(&(&1 in enabled_workers))
      |> Enum.flat_map(fn worker ->
        case worker do
          :chargebee ->
            [Oban.insert(Chargebee.new(args, unique: @sync_unique))]

          :compute_queue ->
            insert_compute_queue(user_ids)

          :listmonk ->
            [Oban.insert(Listmonk.new(args, unique: @sync_unique))]

          :search_index ->
            Enum.map(List.wrap(user_ids), &announce_change/1)

          :talkjs ->
            [Oban.insert(Talkjs.new(args, unique: @sync_unique))]
        end
      end)

    if results == [] or Enum.all?(results, &match?({:ok, _}, &1)) do
      {:ok,
       case user_ids do
         user_id when is_binary(user_id) -> 1
         user_ids when is_list(user_ids) -> length(user_ids)
       end}
    else
      {:error, Enum.filter(results, &match?({:error, _}, &1))}
    end
  end

  # The search index and queues listen for `user_changed`.
  defp announce_change(user_id) do
    with :ok <- Flirtual.Accounts.user_changed(user_id, authorize?: false), do: {:ok, user_id}
  end

  defp insert_compute_queue(user_ids) do
    user_ids
    |> List.wrap()
    |> Enum.flat_map(fn user_id ->
      Enum.map(Matchmaking.kinds(), fn kind ->
        :ok = Matchmaking.enqueue_compute(user_id, kind)
        {:ok, user_id}
      end)
    end)
  end
end
