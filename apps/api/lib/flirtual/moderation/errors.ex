defmodule Flirtual.Moderation.Errors do
  @moduledoc """
  Moderation's errors, each with the code a client acts on. `AccountBanned` and
  `WarningUnacknowledged` answer requests a banned or warned user may not make; the frontend
  shows the ban or the warning when it sees them.
  """

  defmodule AccountBanned do
    @moduledoc "The actor is banned, and this request isn't one a banned user may make."
    @derive {AshRest.ToRestError, status: 403, code: "account_banned"}
    use Splode.Error, class: :forbidden
    def message(_), do: "Your account is banned"
  end

  defmodule BannedUnderage do
    @moduledoc "The birthday the actor gave makes them under 18, so they were just banned."
    @derive {AshRest.ToRestError, status: 403, code: "banned_underage"}
    use Splode.Error, class: :forbidden
    def message(_), do: "You must be at least 18"
  end

  defmodule WarningUnacknowledged do
    @moduledoc "The actor has a warning to acknowledge before they may do this."
    @derive {AshRest.ToRestError, status: 403, code: "warning_unacknowledged"}
    use Splode.Error, class: :forbidden
    def message(_), do: "Acknowledge your warning first"
  end

  defmodule AlreadyAppealed do
    @moduledoc "The actor already appealed the ban they are under."
    @derive {AshRest.ToRestError, status: 409, code: "already_appealed"}
    use Splode.Error, class: :invalid
    def message(_), do: "You already appealed this ban"
  end

  defmodule AgeVerificationUnavailable do
    @moduledoc "Age verification isn't configured, or its provider didn't answer."
    @derive {AshRest.ToRestError, status: 503, code: "age_verification_unavailable"}
    use Splode.Error, class: :unknown
    def message(_), do: "Age verification is unavailable, try again later"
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
