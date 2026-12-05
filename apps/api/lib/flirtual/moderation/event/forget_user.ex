defmodule Flirtual.Moderation.Event.ForgetUser do
  @moduledoc """
  Clears the events of an account its owner deleted, and the images they kept, except
  quarantines, which outlive the account.
  """
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.Media.Storage
  alias Flirtual.Moderation.Event

  @impl true
  def run(input, _options, _context) do
    %{user_id: user_id} = input.arguments
    events = Ash.Query.filter(Event, user_id == ^user_id and type != :image_quarantined)

    retained =
      events
      |> Ash.Query.select([:details])
      |> Ash.read!(authorize?: false)
      |> Enum.map(&Storage.retained_object(&1.details["image_url"]))
      |> Enum.reject(&is_nil/1)

    with {:ok, _} <- Storage.queue_delete_objects(retained) do
      events
      |> Ash.bulk_destroy(:destroy, %{},
        authorize?: false,
        strategy: [:atomic, :stream],
        return_errors?: true
      )
      |> case do
        %Ash.BulkResult{status: :success} -> :ok
        %Ash.BulkResult{errors: errors} -> {:error, errors}
      end
    end
  end
end
