defmodule Flirtual.Moderation.FlagTest do
  @moduledoc "Which moderators' text flags a piece of writing raises."
  use ExUnit.Case, async: false

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Moderation, Repo}

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    for flag <- ["zorb", "snap chat"], do: Moderation.create_flag!(:text, flag, authorize?: false)
    Moderation.create_flag!(:username, "zorbs", authorize?: false)
    :ok
  end

  defp raised(text), do: text |> Moderation.flags_in_text!() |> Enum.map(&to_string(&1.flag))

  # Catches: a flag raised from inside another word, missed in another case or beside
  # punctuation, or a flag of another type raised from text.
  test "a text flag is raised by the whole word or phrase, in any case" do
    assert Enum.map(
             ["add my ZORB!", "zorbs and zorbing", "on Snap Chat?", "snapchat"],
             &raised/1
           ) == [["zorb"], [], ["snap chat"], []]
  end
end
