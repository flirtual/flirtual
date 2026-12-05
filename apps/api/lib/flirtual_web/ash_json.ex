defmodule FlirtualWeb.AshJSON do
  @moduledoc """
  An `Flirtual.Accounts` record as the `/v1` API sends it: every public field and relationship
  that was loaded, without the ones the viewer may not see and without nils, as
  `Flirtual.Encoder` leaves them out.
  """

  alias Flirtual.Accounts.{CustomWeights, Profile}

  # Wire names for fields Ash reserves, and lists clients read even when hidden, so they go out
  # empty rather than missing.
  @renamed %{
    Profile => %{relationship_types: :relationships},
    CustomWeights => %{relationship_types: :relationships}
  }
  @empty_when_hidden %{Profile => [:sexualities, :kinks]}

  @doc "Everything `GET /v1/users/:id` sends, for `Ash.load/3`."
  def user_load do
    [
      :has_password,
      :age,
      :active_at,
      :talkjs_id,
      :talkjs_token,
      :ban,
      :login_locations,
      :age_verifications,
      :last_login_method,
      :match_count,
      :blocked_by_count,
      :passkeys,
      entitlements: [:active, :plan],
      connections: [:avatar_url, :url],
      preferences: [:email_notifications, :push_notifications, :privacy],
      profile: [
        :openness,
        :conscientiousness,
        :agreeableness,
        :timezone,
        :images,
        :prompts,
        :preferences,
        :custom_weights,
        :advanced_filters
      ]
    ]
  end

  def render(records) when is_list(records), do: Enum.map(records, &render/1)

  def render(%resource{} = record) do
    if Ash.Resource.Info.resource?(resource),
      do: render(resource, record),
      else: record
  end

  def render(value), do: value

  defp render(resource, record) do
    renamed = Map.get(@renamed, resource, %{})
    empty_when_hidden = Map.get(@empty_when_hidden, resource, [])

    resource
    |> fields()
    |> Enum.flat_map(fn name ->
      case visible(Map.get(record, name), name in empty_when_hidden) do
        nil -> []
        value -> [{Map.get(renamed, name, name), render(value)}]
      end
    end)
    |> Map.new()
  end

  defp fields(resource) do
    [
      Ash.Resource.Info.public_attributes(resource),
      Ash.Resource.Info.public_calculations(resource),
      Ash.Resource.Info.public_aggregates(resource),
      Ash.Resource.Info.public_relationships(resource)
    ]
    |> Enum.concat()
    |> Enum.map(& &1.name)
  end

  defp visible(%Ash.NotLoaded{}, _), do: nil
  defp visible(%Ash.ForbiddenField{}, true), do: []
  defp visible(%Ash.ForbiddenField{}, false), do: nil
  defp visible(value, _), do: value
end
