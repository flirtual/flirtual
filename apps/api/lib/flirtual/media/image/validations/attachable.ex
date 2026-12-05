defmodule Flirtual.Media.Image.Validations.Attachable do
  @moduledoc """
  An upload can be attached unless its row is on another profile or kept as a banned user's
  hash. The `:attach` upsert's condition guards the same race at write time.
  """
  use Ash.Resource.Validation

  require Ash.Query

  alias Flirtual.Media.{Errors, Image}

  @impl true
  def validate(changeset, _options, %{actor: actor}) do
    original_file = Ash.Changeset.get_attribute(changeset, :original_file)

    Image
    |> Ash.Query.filter(original_file == ^original_file)
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, %Image{suspended_url: nil, profile_id: profile_id}}
      when profile_id in [nil, actor.id] ->
        :ok

      {:ok, nil} ->
        :ok

      {:ok, _} ->
        {:error, Errors.ImageUnavailable.exception(original_file: original_file)}

      error ->
        error
    end
  end
end
