defmodule Flirtual.Accounts.Changes.RecordPlatforms do
  @moduledoc """
  Puts each successful sign-in's platform first in the account's `platforms`.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Accounts.User

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn
      _changeset, %{status: :successful, user_id: user_id, platform: platform} = login
      when not is_nil(user_id) and is_binary(platform) ->
        %Ash.BulkResult{status: :success} =
          User
          |> Ash.Query.filter(id == ^user_id)
          |> Ash.bulk_update!(:record_platform, %{platform: platform},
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
