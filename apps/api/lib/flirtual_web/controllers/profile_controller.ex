defmodule FlirtualWeb.ProfileController do
  use FlirtualWeb, :controller

  import Plug.Conn
  import Phoenix.Controller
  import FlirtualWeb.Utilities

  alias Flirtual.{Entitlement, Policy, Profiles, Users}

  action_fallback(FlirtualWeb.FallbackController)

  def create_images(conn, %{"user_id" => user_id, "_json" => files}) do
    user = Users.get(user_id)
    profile = if user, do: %{user.profile | user: user}

    if is_nil(user) or Policy.cannot?(conn, :update, profile) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, images} <- Profiles.create_images(profile, files) do
        conn |> json(Policy.transform(conn, images))
      end
    end
  end

  def update_images(conn, %{"user_id" => user_id, "_json" => image_ids}) do
    user = Users.get(user_id)
    profile = if user, do: %{user.profile | user: user}

    if is_nil(user) or Policy.cannot?(conn, :update, profile) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, images} <- Profiles.update_images(profile, image_ids) do
        conn |> json(Policy.transform(conn, images))
      end
    end
  end

  def list_by_world(conn, %{"world_id" => world_id})
      when is_binary(world_id) and world_id != "" do
    user = conn.assigns[:session].user
    moderator? = :moderator in user.tags

    with true <- Flirtual.Features.vrchat?() or {:feature_disabled},
         true <-
           moderator? or Entitlement.premium?(user.entitlements) or {:subscription_required},
         true <-
           moderator? or Profiles.has_image_in_world?(user.id, world_id) or {:no_image_in_world} do
      items =
        user.id
        |> Profiles.list_by_world(world_id)
        |> Enum.map(fn {user_id, images} -> %{user_id: user_id, images: images} end)

      conn |> json_with_etag(items)
    else
      {:feature_disabled} -> {:error, {:not_found, :feature_disabled}}
      {:subscription_required} -> {:error, {:forbidden, :subscription_required}}
      {:no_image_in_world} -> {:error, {:forbidden, :no_image_in_world}}
    end
  end

  def list_by_world(_, _), do: {:error, {:bad_request, :invalid_world_id}}
end
