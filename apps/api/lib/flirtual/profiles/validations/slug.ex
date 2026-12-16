defmodule Flirtual.Profiles.Validations.Slug do
  @moduledoc """
  A new `slug`: 3 to 20 letters, digits or underscores, that no other profile has and
  moderation hasn't flagged. Never 22 characters, so it can't be mistaken for a user id.
  """
  use Ash.Resource.Validation

  require Ash.Query

  alias Flirtual.Errors.InvalidInput
  alias Flirtual.Profiles.Profile

  @impl true
  def describe(_options), do: [message: "slug is valid and available", vars: []]

  @impl true
  def validate(changeset, _options, _context) do
    with true <- Ash.Changeset.changing_attribute?(changeset, :slug),
         slug when is_binary(slug) <- Ash.Changeset.get_attribute(changeset, :slug) do
      cond do
        not String.match?(slug, ~r/^[a-zA-Z0-9_]{3,20}$/) -> error(:has_invalid_format)
        taken?(slug, changeset.data.user_id) -> error(:has_already_been_taken)
        Flirtual.Moderation.get_flag!(:username, slug) -> error(:has_already_been_taken)
        true -> :ok
      end
    else
      _ -> :ok
    end
  end

  defp taken?(slug, user_id) do
    Profile
    |> Ash.Query.filter(slug == ^slug and user_id != ^user_id)
    |> Ash.exists?(authorize?: false)
  end

  defp error(code), do: {:error, InvalidInput.exception(field: :slug, code: code)}
end
