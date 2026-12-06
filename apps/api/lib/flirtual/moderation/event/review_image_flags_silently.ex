defmodule Flirtual.Moderation.Event.ReviewImageFlagsSilently do
  @moduledoc """
  Marks the flags on an image reviewed once a moderator removes or quarantines it.
  Backfilled flags hold the image's id as a plain UUID.
  """
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.LegacyShortUUID
  alias Flirtual.Moderation.Event

  @impl true
  def run(input, _options, _context) do
    %{image_id: image_id} = input.arguments
    {:ok, uuid} = LegacyShortUUID.dump(image_id)
    image_ids = [image_id, Ecto.UUID.load!(uuid)]

    Event
    |> Ash.Query.filter(
      type == :flagged_image and fragment("?->>'image_id'", details) in ^image_ids
    )
    |> Ash.bulk_update(:review_silently, %{reviewer_id: input.arguments[:reviewer_id]},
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
