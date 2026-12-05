defmodule Flirtual.Profiles.Changes.ResolveVRChat do
  @moduledoc """
  Turns the VRChat profile someone entered (a link, an id or a name) into its user id and
  display name, before the transaction since it asks VRChat. Input VRChat doesn't know is kept
  as the name alone. Ignored while the VRChat feature is off.
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    if Flirtual.Features.vrchat?(), do: resolve_later(changeset), else: changeset
  end

  defp resolve_later(changeset) do
    Ash.Changeset.before_transaction(changeset, fn changeset ->
      case Ash.Changeset.get_argument(changeset, :vrchat) do
        nil -> changeset
        "" -> set(changeset, "", "")
        input -> set(changeset, resolve(input))
      end
    end)
  end

  defp resolve(input) do
    case Flirtual.VRChat.resolve_input(input) do
      {:ok, %{id: id, display_name: display_name}} -> {id, display_name}
      {:error, _} -> {"", input}
    end
  end

  defp set(changeset, {id, name}), do: set(changeset, id, name)

  defp set(changeset, id, name),
    do: Ash.Changeset.force_change_attributes(changeset, vrchat: id, vrchat_name: name)
end
