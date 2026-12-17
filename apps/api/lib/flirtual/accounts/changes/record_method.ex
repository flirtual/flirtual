defmodule Flirtual.Accounts.Changes.RecordMethod do
  @moduledoc """
  Records a successful sign-in's method on its session.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Accounts.Token

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn
      _changeset, %{status: :successful, session_id: jti, method: method} = login
      when is_binary(jti) and not is_nil(method) ->
        %Ash.BulkResult{status: :success} =
          Token
          |> Ash.Query.filter(jti == ^jti)
          |> Ash.bulk_update!(:record_method, %{method: to_string(method)},
            authorize?: false,
            strategy: [:atomic],
            return_errors?: true
          )

        {:ok, login}

      _changeset, login ->
        {:ok, login}
    end)
  end
end
