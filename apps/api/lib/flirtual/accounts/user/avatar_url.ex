defmodule Flirtual.Accounts.User.AvatarUrl do
  @moduledoc """
  The URL of the user's first profile image in the `variant` asked for, or the placeholder's
  when they have none.
  """
  use Ash.Resource.Calculation

  alias Flirtual.Media.Storage

  @impl true
  # A calculation's dependencies load only the fields named, so name each one `Storage.url` reads.
  def load(_query, _options, _context),
    do: [profile: [images: [:original_file, :external_id, :blur_id, :spatial_id]]]

  @impl true
  def calculate(users, _options, %{arguments: %{variant: variant}}) do
    Enum.map(users, fn user ->
      user.profile
      |> case do
        %{images: [image | _]} -> image
        _ -> nil
      end
      |> Storage.url(variant)
    end)
  end
end
