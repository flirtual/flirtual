defmodule Flirtual.Matchmaking.Refused do
  @moduledoc "Matchmaking refusing what someone asked, with the reason the app shows them."
  use Splode.Error, fields: [:code], class: :invalid

  @statuses %{
    invalid_mode: 400,
    cannot_like_self: 400,
    cannot_block_self: 400,
    blocked: 403,
    confirm_email: 403,
    finish_profile: 403,
    user_not_found: 404,
    already_blocked: 409,
    already_responded: 409,
    already_undone: 409,
    not_blocked: 409,
    nothing_to_undo: 409,
    prospect_visible: 409,
    out_of_browses: 429,
    out_of_likes: 429
  }

  @messages %{
    invalid_mode: "That mode isn't available",
    cannot_like_self: "You can't answer yourself",
    cannot_block_self: "You can't block yourself",
    blocked: "One of you has blocked the other",
    confirm_email: "Confirm your email to keep browsing",
    finish_profile: "Finish your profile to keep browsing",
    user_not_found: "That person isn't here",
    already_blocked: "You've already blocked them",
    already_responded: "You've already answered them",
    already_undone: "You've already undone your last answer",
    not_blocked: "You haven't blocked them",
    nothing_to_undo: "There's nothing to undo",
    prospect_visible: "They can still be seen",
    out_of_browses: "You're out of browses for today",
    out_of_likes: "You're out of likes for today"
  }

  def codes, do: Map.keys(@statuses)
  def status(code), do: Map.fetch!(@statuses, code)

  def message(%{code: code}), do: Map.fetch!(@messages, code)

  defimpl AshRest.ToRestError do
    def to_rest_error(error) do
      %AshRest.Error{
        status: Flirtual.Matchmaking.Refused.status(error.code),
        code: to_string(error.code),
        message: AshRest.Error.message(error)
      }
    end
  end
end
