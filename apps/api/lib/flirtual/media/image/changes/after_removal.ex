defmodule Flirtual.Media.Image.Changes.AfterRemoval do
  @moduledoc """
  Once an image row is gone: deletes its files in a job, which commits with the row, and
  refreshes its owner's status and search document, unless the caller does that itself
  (`context: %{refresh_owner?: false}`).
  """
  use Ash.Resource.Change

  alias Flirtual.Media.Storage

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn changeset, image ->
      with {:ok, _} <- image |> Storage.objects() |> Storage.queue_delete_objects(),
           :ok <- refresh_owner(changeset, image) do
        {:ok, image}
      end
    end)
  end

  defp refresh_owner(%{context: %{refresh_owner?: false}}, _image), do: :ok
  defp refresh_owner(_changeset, %{profile_id: nil}), do: :ok
  defp refresh_owner(_changeset, image), do: Flirtual.Media.refresh_owner(image.profile_id)
end
