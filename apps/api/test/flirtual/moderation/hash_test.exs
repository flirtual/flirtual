defmodule Flirtual.Moderation.HashTest do
  @moduledoc "Recognising an account by what another one already used."
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts

  require Ash.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Moderation, Repo}
  alias Flirtual.Moderation.{Event, Hash}

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    :ok
  end

  # Catches: a hash that no longer matches the ones stored (case, or Gmail's aliases not
  # folded), so a banned account's address comes back unnoticed; or an account's own record
  # flagged as someone else's.
  test "another account's address, in any variant, is flagged; the account's own isn't" do
    [first, second] = [user!(), user!()]
    :ok = Moderation.check_hash(first.id, "email", "ab@gmail.com")
    :ok = Moderation.check_hash(first.id, "email", "ab@gmail.com")
    :ok = Moderation.check_hash(second.id, "email", "A.B+flirtual@Gmail.com")

    hashes = Hash |> Ash.read!() |> Enum.map(&{&1.user_id == first.id, &1.hash}) |> Enum.sort()

    flagged =
      Event
      |> Ash.Query.filter(type == :flagged_duplicate)
      |> Ash.read!(authorize?: false)
      |> Enum.map(& &1.user_id)

    digest = "86ca2ad27318696b41cfc650acfad97bb32194c43e119e465a16359ea74c7105"
    assert {hashes, flagged} == {[{false, digest}, {true, digest}], [second.id]}
  end
end
