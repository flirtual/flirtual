defmodule FlirtualWeb.UsersController do
  use FlirtualWeb, :controller

  require Logger

  import Plug.Conn
  import Phoenix.Controller
  import Ecto.Query

  import FlirtualWeb.Utilities
  import Flirtual.Utilities

  alias Flirtual.{
    Accounts,
    Policy,
    Repo,
    User,
    Users
  }

  alias FlirtualWeb.AshJSON

  action_fallback(FlirtualWeb.FallbackController)

  def get(conn, %{"user_id" => user_id}) do
    case Accounts.get_user(user_id,
           actor: conn.assigns[:session].user,
           load: AshJSON.user_load(),
           not_found_error?: false
         ) do
      {:ok, %Accounts.User{} = user} -> json_with_etag(conn, AshJSON.render(user))
      {:ok, nil} -> {:error, {:not_found, :user_not_found, %{user_id: user_id}}}
    end
  end

  def get(conn, %{"slug" => slug}) do
    user_id =
      if(conn.assigns[:session].user.slug === slug,
        do: conn.assigns[:session].user.id,
        else:
          User
          |> where([u], u.slug == ^slug)
          |> select([u], u.id)
          |> Repo.one()
      )

    if is_nil(user_id) do
      {:error, {:not_found, :user_not_found, %{name: slug}}}
    else
      conn
      |> redirect(to: "/v1/users/#{user_id}")
    end
  end

  def get_relationship(conn, %{"user_id" => user_id}) do
    conn
    |> json_with_etag(
      Policy.transform(conn, User.Relationship.get(conn.assigns[:session].user[:id], user_id))
    )
  end

  def preview(conn, %{"user_id" => user_id}) do
    user = Users.get(user_id)

    if is_nil(user) do
      {:error, {:not_found, :user_not_found, %{user_id: user_id}}}
    else
      conn |> json_with_etag(User.preview(user))
    end
  end

  def update(conn, %{"user_id" => user_id} = params) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :update, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <-
             Users.update(user, params, required: split_to_atom_list(params["required"])) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def add_push_token(conn, %{"user_id" => user_id, "type" => type, "token" => token}) do
    type = to_atom(type)

    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :update, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- User.add_push_token(user, type, token) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def reset_push_count(conn, %{"user_id" => user_id}) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :update, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- User.reset_push_count(user) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def update_rating_prompts(conn, %{"user_id" => user_id} = params) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :update, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- User.update_rating_prompts(user, params) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def remove_news(conn, %{"user_id" => user_id, "news" => news}) when is_list(news) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :update, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- Users.remove_news(user, news) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end
end
