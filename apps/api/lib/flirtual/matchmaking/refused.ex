defmodule Flirtual.Matchmaking.Refused do
  @moduledoc "Matchmaking refusing what someone asked, with the code the app translates."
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

  def codes, do: Map.keys(@statuses)
  def status(code), do: Map.fetch!(@statuses, code)

  def message(%{code: code}), do: "Matchmaking refused: #{code}"

  defimpl AshRest.ToRestError do
    def to_rest_error(error) do
      %AshRest.Error{
        status: Flirtual.Matchmaking.Refused.status(error.code),
        code: to_string(error.code)
      }
    end
  end
end
