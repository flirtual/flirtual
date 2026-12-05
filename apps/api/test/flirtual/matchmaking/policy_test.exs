defmodule Flirtual.Matchmaking.PolicyTest do
  # Who may call each matchmaking and search action, from the rules the old router pipelines
  # and Bodyguard policies enforced. Each row names the bug it catches. Reads answer with
  # nothing rather than refusing, so the likes list is covered in `Flirtual.MatchmakingTest`.
  use ExUnit.Case, async: true

  alias Flirtual.User
  alias Flirtual.Matchmaking.{Block, LikesAndPasses, Prospect, Queue}
  alias Flirtual.Search.Profile

  @self Flirtual.LegacyShortUUID.generate()
  @other Flirtual.LegacyShortUUID.generate()

  defp actor(:anonymous), do: nil
  defp actor(:free), do: %User{id: @self, tags: [], entitlements: []}
  defp actor(:deactivated), do: %{actor(:free) | deactivated_at: ~U[2026-01-01 00:00:00Z]}
  defp actor(:warned), do: %{actor(:free) | moderator_message: "Be kind"}
  defp actor(:debugger), do: %{actor(:free) | tags: [:debugger]}
  defp actor(:admin), do: %{actor(:free) | tags: [:admin]}

  defp can?(actor, resource, action, arguments) do
    actor = actor(actor)

    input =
      case Ash.Resource.Info.action(resource, action) do
        %{type: :action} -> Ash.ActionInput.for_action(resource, action, arguments, actor: actor)
        %{type: :create} -> Ash.Changeset.for_create(resource, action, arguments, actor: actor)
      end

    Ash.can?(input, actor, maybe_is: false, run_queries?: false)
  end

  @rows [
    # Bug: a signed-out visitor reads someone's queue.
    {:anonymous, Queue, :current, %{kind: :love}, false},
    {:free, Queue, :current, %{kind: :love}, true},
    # Bug: a deactivated account keeps browsing.
    {:deactivated, Queue, :current, %{kind: :love}, false},
    {:deactivated, Queue, :dismiss_notice, %{kind: :love}, false},
    # Bug: someone with a moderator warning waiting keeps liking without reading it.
    {:warned, LikesAndPasses, :respond, %{target_id: @other, type: :like, kind: :love}, false},
    {:warned, LikesAndPasses, :undo, %{kind: :love}, false},
    {:warned, Prospect, :skip, %{target_id: @other}, false},
    {:free, LikesAndPasses, :respond, %{target_id: @other, type: :like, kind: :love}, true},
    {:deactivated, LikesAndPasses, :respond, %{target_id: @other, type: :like, kind: :love},
     false},
    # A warning doesn't keep anyone from reading their queue or leaving a match.
    {:warned, Queue, :current, %{kind: :love}, true},
    {:warned, LikesAndPasses, :unmatch, %{target_id: @other}, true},
    # Free accounts see how many and a blurred few.
    {:free, LikesAndPasses, :preview, %{}, true},
    {:anonymous, LikesAndPasses, :preview, %{}, false},
    {:anonymous, Block, :create, %{target_id: @other}, false},
    {:free, Block, :create, %{target_id: @other}, true},
    # Bug: anyone reads how a viewer's search is planned and scored.
    {:free, Profile, :explain, %{kind: :love}, false},
    {:debugger, Profile, :explain, %{kind: :love}, true},
    {:admin, Profile, :explain, %{kind: :love}, true},
    # Bug: anyone reads another person's indexed profile, private fields included.
    {:free, Profile, :document, %{user_id: @other}, false},
    {:free, Profile, :document, %{user_id: @self}, true},
    {:debugger, Profile, :document, %{user_id: @other}, true}
  ]

  for {actor, resource, action, arguments, expected} <- @rows do
    @tag row: {actor, resource, action}
    test "#{inspect(actor)} #{if expected, do: "may", else: "may not"} #{inspect(resource)}.#{action}" do
      assert can?(
               unquote(actor),
               unquote(resource),
               unquote(action),
               unquote(Macro.escape(arguments))
             ) == unquote(expected)
    end
  end
end
