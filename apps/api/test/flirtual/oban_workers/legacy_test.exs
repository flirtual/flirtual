defmodule Flirtual.ObanWorkers.LegacyTest do
  @moduledoc "Jobs the API queued before it moved onto Ash, run as it wrote them."
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Flirtual.Test.Profiles, only: [insert_user: 1, match: 2]

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Chat.Participant
  alias Flirtual.ObanWorkers.{ProcessMatch, Reconcile, Unmatch}
  alias Flirtual.{Repo, Talkjs}

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    :ok
  end

  # Catches: a worker main queued jobs for removed without a successor under its name, so its
  # queued jobs fail once the release lands.
  test "every worker main queued jobs for still runs them" do
    main_workers = [
      "Flirtual.ObanWorkers.Chargebee",
      "Flirtual.ObanWorkers.ChatEmail",
      "Flirtual.ObanWorkers.ChatPush",
      "Flirtual.ObanWorkers.ChatVisibility",
      "Flirtual.ObanWorkers.ComputeQueue",
      "Flirtual.ObanWorkers.Daily",
      "Flirtual.ObanWorkers.DeleteImageObjects",
      "Flirtual.ObanWorkers.Discord",
      "Flirtual.ObanWorkers.Email",
      "Flirtual.ObanWorkers.Freshdesk",
      "Flirtual.ObanWorkers.ImageClassify",
      "Flirtual.ObanWorkers.ImageSpatial",
      "Flirtual.ObanWorkers.LikeDigest",
      "Flirtual.ObanWorkers.Listmonk",
      "Flirtual.ObanWorkers.ProcessMatch",
      "Flirtual.ObanWorkers.PruneAccount",
      "Flirtual.ObanWorkers.PruneIdempotency",
      "Flirtual.ObanWorkers.Push",
      "Flirtual.ObanWorkers.Reconcile",
      "Flirtual.ObanWorkers.RefreshConnection",
      "Flirtual.ObanWorkers.RevenueCatEvent",
      "Flirtual.ObanWorkers.RevokeConnection",
      "Flirtual.ObanWorkers.SearchIndex",
      "Flirtual.ObanWorkers.Talkjs",
      "Flirtual.ObanWorkers.TalkjsBatch",
      "Flirtual.ObanWorkers.Unmatch",
      "Flirtual.ObanWorkers.Unobserve",
      "Flirtual.ObanWorkers.Weekly"
    ]

    assert Enum.reject(main_workers, &match?({:ok, _}, Oban.Worker.from_string(&1))) == []
  end

  # Catches: main's scheduled reconciles dropped instead of queued as the billing reconcile.
  test "a reconcile main scheduled queues the customer's reconcile" do
    user = insert_user("reconciled")

    Oban.Testing.with_testing_mode(:manual, fn ->
      assert :ok = perform_job(Reconcile, %{"user_id" => user.id})

      assert [%Oban.Job{queue: "billing"}] =
               all_enqueued(worker: Flirtual.Billing.Customer.AshOban.Worker.Reconcile)
    end)
  end

  # Catches: main's duplicate reconciles for a user, all due at once, each reaching RevenueCat; or
  # a webhook dropped while a reconcile that has already asked the stores runs.
  test "main's reconciles join a running reconcile; a webhook's queues another" do
    import Ecto.Query, only: [from: 2]

    user = insert_user("reconcileburst")
    worker = Flirtual.Billing.Customer.AshOban.Worker.Reconcile

    Oban.Testing.with_testing_mode(:manual, fn ->
      for _ <- 1..3, do: assert(:ok = perform_job(Reconcile, %{"user_id" => user.id}))
      assert [%Oban.Job{id: running}] = all_enqueued(worker: worker)

      Repo.update_all(from(job in Oban.Job, where: job.id == ^running), set: [state: "executing"])

      assert :ok = perform_job(Reconcile, %{"user_id" => user.id})
      assert [] = all_enqueued(worker: worker)

      {:ok, customer} = Flirtual.Billing.get_customer(user.id, authorize?: false)
      for _ <- 1..2, do: assert(:ok = Flirtual.Billing.queue_reconcile(customer))
      assert [%Oban.Job{}] = all_enqueued(worker: worker)
    end)
  end

  defp open_participants(a, b) do
    import Ecto.Query, only: [from: 2]

    conversation_id = Talkjs.new_conversation_id(a, b)

    Repo.aggregate(
      from(participant in Participant,
        where: participant.conversation_id == ^conversation_id and is_nil(participant.left_at)
      ),
      :count
    )
  end

  defp process_match(a, b),
    do: perform_job(ProcessMatch, %{"user_id" => a.id, "target_id" => b.id, "kind" => "love"})

  # Catches: a match made while main's machines served opening no conversation, or one for a
  # pair who've since unmatched opening it anyway.
  test "a match main queued opens the conversation, unless they've unmatched since" do
    [a, b, c] = for name <- ~w(matcha matchb matchc), do: insert_user(name)
    :ok = match(a, b)

    Oban.Testing.with_testing_mode(:inline, fn ->
      assert {process_match(a, b), process_match(a, c)} == {:ok, :ok}
    end)

    assert {open_participants(a, b), open_participants(a, c)} == {2, 0}
  end

  # Catches: an unmatch main queued leaving the conversation open.
  test "an unmatch main queued closes the conversation" do
    [a, b] = for name <- ~w(unmatcha unmatchb), do: insert_user(name)
    :ok = match(a, b)

    Oban.Testing.with_testing_mode(:inline, fn ->
      :ok = process_match(a, b)
      Repo.delete_all(Flirtual.Matchmaking.LikesAndPasses)
      assert :ok = perform_job(Unmatch, %{"user_id" => a.id, "target_id" => b.id})
    end)

    assert open_participants(a, b) == 0
  end
end
