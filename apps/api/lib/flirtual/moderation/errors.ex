defmodule Flirtual.Moderation.Errors do
  @moduledoc """
  Moderation's errors, each with the code a client acts on. `AccountBanned` and
  `WarningUnacknowledged` answer requests a banned or warned user may not make; the frontend
  shows the ban or the warning when it sees them.
  """

  defmodule AccountBanned do
    @moduledoc "The actor is banned, and this request isn't one a banned user may make."
    use Splode.Error, class: :forbidden
    def message(_), do: "Your account is banned"
  end

  defmodule WarningUnacknowledged do
    @moduledoc "The actor has a warning to acknowledge before they may do this."
    use Splode.Error, class: :forbidden
    def message(_), do: "Acknowledge your warning first"
  end

  defmodule AlreadyAppealed do
    @moduledoc "The actor already appealed the ban they are under."
    use Splode.Error, class: :invalid
    def message(_), do: "You already appealed this ban"
  end

  defmodule RateLimited do
    @moduledoc "Too many of these requests, too quickly."
    use Splode.Error, fields: [:retry_after], class: :invalid
    def message(_), do: "Too many requests, try again later"
  end

  defmodule AgeVerificationUnavailable do
    @moduledoc "Age verification isn't configured, or its provider didn't answer."
    use Splode.Error, class: :unknown
    def message(_), do: "Age verification is unavailable, try again later"
  end
end

for {module, status, code} <- [
      {Flirtual.Moderation.Errors.AccountBanned, 403, "account_banned"},
      {Flirtual.Moderation.Errors.WarningUnacknowledged, 403, "warning_unacknowledged"},
      {Flirtual.Moderation.Errors.AlreadyAppealed, 409, "already_appealed"},
      {Flirtual.Moderation.Errors.RateLimited, 429, "rate_limited"},
      {Flirtual.Moderation.Errors.AgeVerificationUnavailable, 503, "age_verification_unavailable"}
    ] do
  defimpl AshRest.ToRestError, for: module do
    @status status
    @code code
    # Splode prefixes a message with its bread crumbs, which name our modules.
    def to_rest_error(error),
      do: %AshRest.Error{
        status: @status,
        code: @code,
        message: Exception.message(%{error | bread_crumbs: []})
      }
  end
end

defimpl AshRest.ToRestError, for: AshStateMachine.Errors.NoMatchingTransition do
  # Its own message names the states, which say nothing a client doesn't already know.
  def to_rest_error(error) do
    %AshRest.Error{
      status: 409,
      code: "invalid_transition",
      message: "Can't #{error.action} from #{error.old_state}"
    }
  end
end
