defmodule Flirtual.Accounts.Changes.RecordPlatforms do
  @moduledoc """
  Keeps the account's `platforms` in step with its successful sign-ins: each platform it signed
  in on, most recent first.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Accounts.{Login, User}

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn
      _changeset, %{status: :successful, user_id: user_id} = login when not is_nil(user_id) ->
        platforms =
          Login
          |> Ash.Query.for_read(:platforms, %{user_id: user_id})
          |> Ash.read!()
          |> Enum.map(& &1.platform)

        %Ash.BulkResult{status: :success} =
          User
          |> Ash.Query.filter(id == ^user_id)
          |> Ash.bulk_update!(:update_platforms, %{platforms: platforms},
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
