defmodule Flirtual.Matchmaking.Block.Create do
  @moduledoc """
  Blocks someone the actor can see, once. In the same transaction, forgets the actor's answers to
  them and drops each from the other's queues; a block made while they were up next counts as a
  pass in that mode, so blocking can't skip the limits. The conversation closes once it commits.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.{Accounts, Matchmaking}
  alias Flirtual.Matchmaking.{Block, Prospect, Refused}

  @impl true
  def change(changeset, opts, %{actor: actor}) do
    target_id = Ash.Changeset.get_argument(changeset, :user_id)
    check_visible? = Keyword.get(opts, :check_visible?, true)

    changeset
    |> Ash.Changeset.before_action(&check(&1, actor, target_id, check_visible?))
    |> Ash.Changeset.after_action(fn _changeset, block ->
      forget(actor, target_id)
      {:ok, block}
    end)
    |> Ash.Changeset.after_transaction(fn
      _changeset, {:ok, block} ->
        Flirtual.Chat.broadcast_closed_between(actor.id, target_id)
        {:ok, block}

      _changeset, error ->
        error
    end)
  end

  defp check(changeset, actor, target_id, check_visible?) do
    cond do
      actor.id == target_id ->
        Ash.Changeset.add_error(changeset, Refused.exception(code: :cannot_block_self))

      check_visible? and not visible?(actor, target_id) ->
        Ash.Changeset.add_error(changeset, Refused.exception(code: :user_not_found))

      Block
      |> Ash.Query.filter(profile_id == ^actor.id and target_id == ^target_id)
      |> Ash.exists?(authorize?: false) ->
        Ash.Changeset.add_error(changeset, Refused.exception(code: :already_blocked))

      true ->
        Ash.Changeset.force_change_attribute(changeset, :target_id, target_id)
    end
  end

  defp visible?(actor, target_id),
    do:
      match?({:ok, %{}}, Ash.get(Flirtual.Accounts.User, target_id, actor: actor, error?: false))

  defp forget(actor, target_id) do
    pass_kinds =
      Prospect
      |> Ash.Query.filter(
        profile_id == ^actor.id and target_id == ^target_id and is_nil(completed_at)
      )
      |> Ash.read!(authorize?: false)
      |> Enum.map(& &1.kind)

    :ok = Matchmaking.forget_answers(actor.id, target_id)

    Prospect
    |> Ash.Query.filter(
      (profile_id == ^actor.id and target_id == ^target_id) or
        (profile_id == ^target_id and target_id == ^actor.id)
    )
    |> Ash.bulk_destroy!(:destroy, %{}, strategy: :atomic, authorize?: false)

    count_passes(actor, pass_kinds)

    for user_id <- [actor.id, target_id],
        do: :ok = Accounts.user_changed(user_id, authorize?: false)

    :ok
  end

  defp count_passes(_actor, []), do: :ok

  defp count_passes(actor, kinds) do
    Accounts.count_pass!(actor)

    Enum.each(kinds, fn kind ->
      actor.id
      |> Matchmaking.open_queue!(kind)
      |> Ash.update!(%{counter: :passes}, action: :count, authorize?: false)
    end)
  end
end
