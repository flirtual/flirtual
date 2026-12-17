defmodule Flirtual.Media.Image.Changes.MakeSpatial do
  @moduledoc """
  The `:make_spatial` action: before the transaction, has stereo2spatial convert the upload
  and stores the result, then records its `spatial_id`.
  """
  use Ash.Resource.Change

  alias Flirtual.Stereo2Spatial

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.before_transaction(changeset, fn changeset ->
      spatial_id = Ecto.UUID.generate()

      case Stereo2Spatial.convert(changeset.data, spatial_id) do
        :ok ->
          Ash.Changeset.force_change_attribute(changeset, :spatial_id, spatial_id)

        :unreachable ->
          snooze(changeset)

        {:error, {:convert_failed, status}} when status in 502..504 ->
          snooze(changeset)

        {:error, reason} ->
          Ash.Changeset.add_error(changeset, "conversion failed: #{inspect(reason)}")
      end
    end)
  end

  defp snooze(changeset),
    do: Ash.Changeset.add_error(changeset, AshOban.Errors.SnoozeJob.exception(snooze_for: 3600))

  @doc "Seconds before retrying a conversion: doubling from a minute, at most an hour."
  def backoff(%Oban.Job{attempt: attempt}), do: min(60 * 2 ** (attempt - 1), 3600)

  defmodule Enqueue do
    @moduledoc "Queues the spatial conversion of an upload attached as side-by-side stereo."
    use Ash.Resource.Change

    @impl true
    def change(changeset, _options, _context) do
      Ash.Changeset.after_action(changeset, fn changeset, image ->
        if Ash.Changeset.get_argument(changeset, :stereo) == true and is_nil(image.spatial_id),
          do: AshOban.run_trigger(image, :make_spatial)

        {:ok, image}
      end)
    end
  end
end
