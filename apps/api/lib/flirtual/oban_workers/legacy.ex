# Workers the API had before it moved onto Ash, kept under their old names so the jobs it queued
# still run once the new release takes over: Oban finds a job's worker by the name on its row.
# Each hands its job to the code that does that work now. Production held 24,051 scheduled
# `Reconcile` jobs, the last due 2027-06-05; the others are queued as they happen, so only those
# in flight when the release lands reach them. Remove these once `oban_jobs` has no incomplete
# job for any of them.

defmodule Flirtual.ObanWorkers.Reconcile do
  @moduledoc "A reconcile of a customer's entitlements, queued on `Flirtual.Billing.Customer`."
  use Oban.Worker, queue: :default, max_attempts: 8

  alias Flirtual.Billing

  @unique [period: :infinity, states: :incomplete, keys: [:primary_key]]

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"user_id" => user_id}}) do
    case Billing.get_customer(user_id, authorize?: false) do
      {:ok, %Billing.Customer{} = customer} -> Billing.queue_reconcile(customer, unique: @unique)
      {:ok, nil} -> :ok
    end
  end
end

defmodule Flirtual.ObanWorkers.ProcessMatch do
  @moduledoc "A match's conversation and notification, unless they've unmatched since."
  use Oban.Worker, queue: :notifications

  require Ash.Query

  alias Flirtual.Matchmaking.{LikesAndPasses, Signals}

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"user_id" => user_id, "target_id" => target_id, "kind" => kind}}) do
    if liked?(user_id, target_id) and liked?(target_id, user_id) do
      signal =
        Signals.UsersMatched.new!(%{
          signal_id: Ash.UUIDv7.generate(),
          user_id: user_id,
          target_id: target_id,
          kind: kind
        })

      LikesAndPasses
      |> Ash.ActionInput.for_action(:notify_match, %{signal: signal})
      |> Ash.run_action(authorize?: false)
    else
      :ok
    end
  end

  defp liked?(profile_id, target_id) do
    LikesAndPasses
    |> Ash.Query.filter(profile_id == ^profile_id and target_id == ^target_id and type == :like)
    |> Ash.exists?(authorize?: false)
  end
end

defmodule Flirtual.ObanWorkers.Unmatch do
  @moduledoc "Closing an unmatched pair's conversation, unless they've matched again since."
  use Oban.Worker, queue: :notifications

  alias Flirtual.Matchmaking.{LikesAndPasses, Signals}

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"user_id" => user_id, "target_id" => target_id}}) do
    signal =
      Signals.UsersUnmatched.new!(%{
        signal_id: Ash.UUIDv7.generate(),
        user_id: user_id,
        target_id: target_id
      })

    LikesAndPasses
    |> Ash.ActionInput.for_action(:close_conversation, %{signal: signal})
    |> Ash.run_action(authorize?: false)
  end
end

defmodule Flirtual.ObanWorkers.ComputeQueue do
  @moduledoc "A queue recompute, queued on `Flirtual.Matchmaking.Queue`."
  use Oban.Worker, queue: :matchmaking

  alias Flirtual.{Accounts, Matchmaking}

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"user_id" => user_id, "kind" => kind}}) do
    with %{} <- Accounts.get_user!(user_id, authorize?: false, not_found_error?: false),
         {:ok, kind} <- Matchmaking.Kind.cast_input(kind, []) do
      Matchmaking.enqueue_compute(user_id, kind)
    else
      _ -> :ok
    end
  end
end

defmodule Flirtual.ObanWorkers.SearchIndex do
  @moduledoc """
  A user's search document. `user_changed` reindexes them and runs the sync to TalkJS, Listmonk
  and Chargebee along with it, which those workers' jobs asked for too.
  """
  use Oban.Worker, queue: :default

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"reindex" => true}}),
    do: {:cancel, "the index rebuilds itself when empty"}

  def perform(%Oban.Job{args: args}), do: Flirtual.ObanWorkers.Legacy.user_changed(args)
end

defmodule Flirtual.ObanWorkers.Talkjs do
  @moduledoc "A user's TalkJS sync; see `Flirtual.ObanWorkers.SearchIndex`."
  use Oban.Worker, queue: :default

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}), do: Flirtual.ObanWorkers.Legacy.user_changed(args)
end

defmodule Flirtual.ObanWorkers.Listmonk do
  @moduledoc "A user's Listmonk sync; see `Flirtual.ObanWorkers.SearchIndex`."
  use Oban.Worker, queue: :default

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}), do: Flirtual.ObanWorkers.Legacy.user_changed(args)
end

defmodule Flirtual.ObanWorkers.Chargebee do
  @moduledoc "A user's Chargebee sync; see `Flirtual.ObanWorkers.SearchIndex`."
  use Oban.Worker, queue: :default

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}), do: Flirtual.ObanWorkers.Legacy.user_changed(args)
end

defmodule Flirtual.ObanWorkers.ImageClassify do
  @moduledoc "An image's classification, queued on `Flirtual.Media.Image`."
  use Oban.Worker, queue: :image_classification

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"image_id" => image_id}}),
    do: Flirtual.ObanWorkers.Legacy.run_image_trigger(image_id, :classify)
end

defmodule Flirtual.ObanWorkers.ImageSpatial do
  @moduledoc "An image's spatial variant, queued on `Flirtual.Media.Image`."
  use Oban.Worker, queue: :image_spatial

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"image_id" => image_id}}),
    do: Flirtual.ObanWorkers.Legacy.run_image_trigger(image_id, :make_spatial)
end

defmodule Flirtual.ObanWorkers.RevenueCatEvent do
  @moduledoc "A RevenueCat webhook that failed and waits to be tried again."
  use Oban.Worker, queue: :default, max_attempts: 6

  alias Flirtual.Billing.Webhooks.RevenueCat

  @impl Oban.Worker
  def perform(%Oban.Job{args: payload}) do
    with {:ok, type} <- RevenueCat.parse_event_type(payload),
         {:ok, _} <- RevenueCat.handle_event(type, payload) do
      :ok
    else
      {:error, :retry, reason} -> {:error, reason}
      {:error, reason} -> {:cancel, reason}
    end
  end
end

defmodule Flirtual.ObanWorkers.RevokeConnection do
  @moduledoc "Revoking a removed connection's grant with its provider."
  use Oban.Worker, queue: :default, max_attempts: 10

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"type" => type} = args}) do
    Flirtual.Connections.Providers.module!(String.to_existing_atom(type)).revoke(%{
      access_token: args["access_token"],
      refresh_token: args["refresh_token"]
    })
  end
end

defmodule Flirtual.ObanWorkers.Legacy do
  @moduledoc false

  alias Flirtual.{Accounts, Media}

  def user_changed(%{"user_id" => user_id}), do: user_changed(%{"user_ids" => [user_id]})

  def user_changed(%{"user_ids" => user_ids}) do
    Enum.each(user_ids, &Accounts.user_changed!(&1, authorize?: false))
  end

  def run_image_trigger(image_id, trigger) do
    case Ash.get(Media.Image, image_id, authorize?: false, not_found_error?: false) do
      {:ok, %Media.Image{} = image} -> AshOban.run_trigger(image, trigger)
      {:ok, nil} -> :ok
    end

    :ok
  end
end
