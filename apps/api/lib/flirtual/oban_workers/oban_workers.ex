defmodule Flirtual.ObanWorkers do
  alias Flirtual.ObanWorkers.{
    Listmonk,
    Talkjs
  }

  alias Flirtual.Matchmaking
  alias Flirtual.User

  @sync_unique [period: :infinity, states: [:available, :scheduled]]

  def update_user(
        user_ids,
        workers \\ [:compute_queue, :listmonk, :user_changed, :talkjs]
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
      # The signal is ours; only the integrations it sits beside can be turned off.
      |> Enum.filter(&(&1 == :user_changed or &1 in enabled_workers))
      |> Enum.flat_map(fn worker ->
        case worker do
          :compute_queue ->
            insert_compute_queue(user_ids)

          :listmonk ->
            [Oban.insert(Listmonk.new(args, unique: @sync_unique))]

          :user_changed ->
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

  # Search, matchmaking queues and the Chargebee sync listen for `user_changed`.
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
