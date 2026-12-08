defmodule FlirtualWeb.MovedRoute do
  @moduledoc """
  Serves a `/v1` path that a service outside the app still calls from the `/v2` route it moved
  to. `:to` is that route's path under `/v2`, with an atom for each of the old path's parameters.
  """
  @behaviour Plug

  @impl true
  def init(options), do: Keyword.fetch!(options, :to)

  @impl true
  def call(conn, to) do
    path_info =
      Enum.map(to, fn
        parameter when is_atom(parameter) ->
          Map.fetch!(conn.path_params, Atom.to_string(parameter))

        segment ->
          segment
      end)

    FlirtualWeb.RestRouter.call(%{conn | script_name: ["v2"], path_info: path_info}, [])
  end
end
