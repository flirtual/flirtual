defmodule FlirtualWeb.LegacyController do
  @moduledoc """
  The `/v1` routes callers that don't update with a deploy still use, each answered by the `/v2`
  route or function that replaced it: notification replies from iOS and Android builds installed
  before `/v2`, the upload and session transfer workers deployed before the API, and the
  feedback bot. Remove it once those builds have aged out and the others call `/v2`.
  """
  use FlirtualWeb, :controller

  def record_variants(conn, _params), do: rest(conn, ["media", "variants"])

  def feedback(conn, %{"slug" => slug}), do: rest(conn, ["profiles", slug, "feedback"])

  def send_message(conn, %{"conversation_id" => conversation_id}),
    do: rest(conn, ["conversations", conversation_id, "messages"])

  def transfer_session(conn, _params), do: rest(conn, ["session", "transfer"])

  defp rest(conn, path_info),
    do: FlirtualWeb.RestRouter.call(%{conn | script_name: ["v2"], path_info: path_info}, [])
end
