defmodule Flirtual.User.Profile.Image do
  @moduledoc """
  The Ecto view of `profile_images`, for the profiles and users still serialized through
  Ecto. `Flirtual.Media.Image` owns the table and every write to it.
  """
  use Flirtual.Schema
  use Flirtual.Policy.Target, policy: Flirtual.User.Profile.Image.Policy

  alias Flirtual.Media.Storage
  alias Flirtual.User.Profile

  schema "profile_images" do
    belongs_to(:profile, Profile, references: :user_id)

    field(:original_file, :string)
    field(:external_id, :string)
    field(:blur_id, :string)
    field(:blur_hash, :string)
    field(:hash, :integer)
    field(:order, :integer)
    field(:spatial_id, :string)
    field(:author_id, :string)
    field(:author_name, :string)
    field(:world_id, :string)
    field(:world_name, :string)
    field(:suspended_url, :string)

    timestamps()
  end

  @doc "See `Flirtual.Media.Storage.url/2`."
  def url(image, variant \\ "full"), do: Storage.url(image, variant)

  defimpl Jason.Encoder do
    use Flirtual.Encoder,
      only: [
        :id,
        :original_file,
        :external_id,
        :blur_hash,
        :spatial_id,
        :updated_at,
        :created_at,
        :author_id,
        :author_name,
        :world_id,
        :world_name
      ]
  end
end
