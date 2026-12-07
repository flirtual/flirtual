defmodule Flirtual.Accounts.Actions.Feedback do
  @moduledoc """
  What the feedback bot shows of a visible user, found by their profile's id or slug: their bio,
  how many images they have, and the first one's URL. Anyone not visible is not found, and so is
  `me`, since the bot is nobody's profile.
  """
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Ash.Error.Query.NotFound
  alias Flirtual.Accounts.User
  alias Flirtual.Media.Storage

  @impl true
  def run(input, _options, _context) do
    case Ash.ActionInput.get_argument(input, :profile_id) do
      %Ash.Union{type: :id, value: id} -> show(Ash.Query.filter(User, id == ^id))
      %Ash.Union{type: :slug, value: slug} -> show(Ash.Query.filter(User, profile.slug == ^slug))
      %Ash.Union{type: :me} -> {:error, NotFound.exception(resource: User)}
    end
  end

  defp show(query) do
    query
    |> Ash.Query.filter(status == :visible)
    |> Ash.Query.load(profile: :images)
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, %User{profile: profile}} ->
        {:ok,
         %{
           bio: profile.biography,
           image_count: length(profile.images),
           image_url: profile.images |> List.first() |> Storage.url("profile")
         }}

      {:ok, nil} ->
        {:error, NotFound.exception(resource: User)}

      {:error, _} = error ->
        error
    end
  end
end
