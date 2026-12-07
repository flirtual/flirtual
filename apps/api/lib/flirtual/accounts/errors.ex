defmodule Flirtual.Accounts.Errors do
  @moduledoc "Accounts' errors, each with the code a client acts on."

  defmodule AccountDeactivated do
    @moduledoc "The actor deactivated their account, and must reactivate it to do this."
    @derive {AshRest.ToRestError, status: 403, code: "account_deactivated"}
    use Splode.Error, class: :forbidden
    def message(_), do: "Reactivate your account first"
  end
end
