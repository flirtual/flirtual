defmodule Flirtual.Profiles.Validations.Playlist do
  @moduledoc "A playlist is empty or a link to a playlist on a music service the app embeds."
  use Ash.Resource.Validation

  alias Ash.Error.Changes.InvalidAttribute

  @patterns [
    ~r/^https?:\/\/open\.spotify\.com\/playlist\/[\dA-Za-z]+/,
    ~r/^https?:\/\/music\.youtube\.com\/playlist\?list=[\dA-Za-z-]+/,
    ~r/^https?:\/\/music\.apple\.com\/(?:[a-z]{2}\/)?playlist(?:\/[^\/]+)?\/pl\.[\dA-Za-z-]+/,
    ~r/^https?:\/\/(www\.|listen\.)?tidal\.com\/(browse\/)?playlist\/[\dA-Za-z-]+/,
    ~r/^https?:\/\/music\.amazon\.[.a-z]+\/(user-)?playlists\/[\dA-Za-z]+/,
    ~r/^https?:\/\/(www\.)?deezer\.com\/(?:[a-z]{2}\/)?playlist\/[\dA-Za-z-]+/,
    ~r/^https?:\/\/(www\.)?soundcloud\.com\/[\dA-Za-z-_]+\/sets\/[\dA-Za-z-_]+/,
    ~r/^https?:\/\/(www\.)?mixcloud\.com\/[\d\p{L}\-_]+\/(?:playlists\/)?[\d\p{L}\-_]+/u
  ]

  @impl true
  def validate(changeset, _options, _context) do
    with true <- Ash.Changeset.changing_attribute?(changeset, :playlist),
         playlist when playlist not in [nil, ""] <-
           Ash.Changeset.get_attribute(changeset, :playlist),
         false <- Enum.any?(@patterns, &Regex.match?(&1, playlist)) do
      {:error, InvalidAttribute.exception(field: :playlist, message: "is not a playlist link")}
    else
      _ -> :ok
    end
  end

  @impl true
  def describe(_options), do: [message: "playlist must be a playlist link", vars: []]
end
