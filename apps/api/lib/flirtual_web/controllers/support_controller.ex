defmodule FlirtualWeb.SupportController do
  use FlirtualWeb, :controller

  import Plug.Conn
  import FlirtualWeb.Utilities

  alias Flirtual.{IpAddress, Support, User}

  action_fallback(FlirtualWeb.FallbackController)

  @hour 3_600_000

  def list_articles(conn, params) do
    with :ok <- available() do
      json_with_etag(conn, Support.articles(params["q"]))
    end
  end

  def get_article(conn, %{"article_id" => article_id}) do
    with :ok <- available(),
         %{} = article <-
           Support.article(article_id) || {:error, {:not_found, :not_found}} do
      json_with_etag(conn, article)
    end
  end

  def create_ticket(conn, params) do
    user = conn.assigns[:user]

    with :ok <- available(),
         :ok <- rate_limit("support_ip:#{IpAddress.normalize(get_conn_ip(conn))}"),
         :ok <- rate_limit(user),
         :ok <- created(Support.create_ticket(user, params)) do
      send_resp(conn, :no_content, "")
    end
  end

  defp available do
    if Support.available?(), do: :ok, else: {:error, {:not_found, :internal_server_error}}
  end

  defp rate_limit(%User{id: id}), do: rate_limit("support_user:#{id}")
  defp rate_limit(nil), do: :ok

  defp rate_limit(bucket) when is_binary(bucket) do
    case ExRated.check_rate(bucket, @hour, 10) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, {:too_many_requests, :message_rate_limit}}
    end
  end

  defp created(:ok), do: :ok
  defp created({:error, %Ecto.Changeset{}} = error), do: error
  defp created({:error, _}), do: {:error, {:bad_gateway, :internal_server_error}}
end
