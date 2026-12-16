defmodule Flirtual.Profiles.Changes.NormalizeColors do
  @moduledoc """
  Stores profile colours lowercased, and a pair matching either default theme gradient as no
  colours at all, so the profile follows the theme.
  """
  use Ash.Resource.Change

  @defaults [{"#ff8975", "#e9658b"}, {"#b24592", "#e9658b"}]

  @impl true
  def change(changeset, _options, _context) do
    colors =
      for field <- [:color_1, :color_2] do
        changeset |> Ash.Changeset.get_attribute(field) |> downcase()
      end

    case List.to_tuple(colors) do
      pair when pair in @defaults ->
        Ash.Changeset.force_change_attributes(changeset, color_1: nil, color_2: nil)

      {color_1, color_2} ->
        Ash.Changeset.force_change_attributes(changeset, color_1: color_1, color_2: color_2)
    end
  end

  defp downcase(nil), do: nil
  defp downcase(color), do: String.downcase(color)
end
