defmodule AshRest.Router do
  @moduledoc """
  A plug serving the routes of the given domains, and their OpenAPI document.

  ```elixir
  defmodule MyAppWeb.RestRouter do
    use AshRest.Router,
      otp_app: :my_app,
      domains: [MyApp.Accounts],
      open_api: "/open_api",
      title: "My App"
  end
  ```

  ## Options

  #{Spark.Options.docs(AshRest.Router.Options.schema())}

  Forward to it from Phoenix after whatever sets the actor (`Ash.PlugHelpers.set_actor/2`):

  ```elixir
  forward "/api/rest", MyAppWeb.RestRouter
  ```

  Every answer is JSON. Records go through `AshRest.Serializer`, errors through
  `AshRest.Error`. A successful answer carries a weak `ETag`, and a request whose
  `If-None-Match` matches it gets a bodyless 304.
  """

  alias Ash.Resource.Info
  alias AshRest.{Error, Includes, Route, Serializer}

  defmacro __using__(options) do
    quote do
      @behaviour Plug
      @options Spark.Options.validate!(unquote(options), AshRest.Router.Options.schema())

      @impl Plug
      def init(options), do: options

      @impl Plug
      def call(conn, _options), do: AshRest.Router.call(conn, @options)

      @doc "The router's OpenAPI document."
      def spec(prefix \\ ""), do: AshRest.OpenApi.spec(@options, prefix)
    end
  end

  @reserved ["include", "limit", "offset"]

  @doc false
  def call(%Plug.Conn{method: "GET"} = conn, options) do
    conn = Plug.Conn.fetch_query_params(conn)

    cond do
      options[:open_api] && conn.path_info == segments(options[:open_api]) ->
        send_json(conn, 200, AshRest.OpenApi.spec(options, mount_path(conn)))

      match = match(options[:domains], conn.path_info) ->
        {route, path_params} = match

        case run(route, path_params, conn) do
          {:ok, data} -> send_etagged(conn, data)
          {:error, error} -> send_error(conn, error)
        end

      true ->
        send_error(conn, Error.not_found())
    end
  end

  def call(conn, _options), do: send_error(conn, Error.not_found())

  # Each domain matches its own routes, compiled by `AshRest.Domain.Persisters.DefineRouter`.
  defp match(domains, path_info) do
    Enum.find_value(domains, fn domain ->
      case domain.rest_match_route(path_info) do
        {:ok, route, params} -> {route, params}
        :error -> nil
      end
    end)
  end

  defp segments(path), do: String.split(path, "/", trim: true)

  # Where Phoenix's `forward` mounted the router, for the paths in the OpenAPI document.
  defp mount_path(%Plug.Conn{script_name: []}), do: ""
  defp mount_path(%Plug.Conn{script_name: segments}), do: "/" <> Enum.join(segments, "/")

  defp run(%Route{resource: resource} = route, path_params, conn) do
    action = Info.action(resource, route.action)
    params = Map.merge(Map.drop(conn.query_params, @reserved), path_params)
    {arguments, filter} = Map.split(params, Enum.map(action.arguments, &to_string(&1.name)))
    # Query parameters only reach the action as arguments; path params may also filter.
    filter = Map.take(filter, Map.keys(path_params))

    with {:ok, include} <- Includes.parse(conn.query_params["include"], resource, route.include),
         {:ok, query} <- query(route, action, arguments, filter, include, conn),
         {:ok, result} <- read(route, query) do
      render(route, action, result, include)
    end
  end

  defp read(%Route{type: :get}, query), do: Ash.read_one(query)
  defp read(%Route{type: :index}, query), do: Ash.read(query)

  defp query(route, action, arguments, filter, include, conn) do
    query =
      route.resource
      |> Ash.Query.for_read(action.name, arguments,
        actor: Ash.PlugHelpers.get_actor(conn),
        tenant: Ash.PlugHelpers.get_tenant(conn),
        context: Ash.PlugHelpers.get_context(conn) || %{}
      )
      |> Ash.Query.filter_input(filter)
      |> Ash.Query.load(Includes.load(route.resource, include))

    case {route.type, action.pagination} do
      {:index, %{offset?: true}} -> paginate(query, conn.query_params)
      _ -> {:ok, query}
    end
  end

  defp paginate(query, params) do
    with {:ok, limit} <- integer(params["limit"], "limit"),
         {:ok, offset} <- integer(params["offset"], "offset") do
      {:ok,
       Ash.Query.page(
         query,
         Enum.reject([limit: limit, offset: offset, count: false], &is_nil(elem(&1, 1)))
       )}
    end
  end

  defp integer(nil, _name), do: {:ok, nil}

  defp integer(value, name) do
    case Integer.parse(value) do
      {integer, ""} when integer >= 0 ->
        {:ok, integer}

      _ ->
        {:error,
         %Error{
           status: 400,
           code: "invalid_page",
           message: "#{name} must be a whole number",
           fields: [name]
         }}
    end
  end

  defp render(%Route{type: :get}, _action, nil, _include), do: {:error, Error.not_found()}

  defp render(%Route{type: :get}, _action, record, include),
    do: {:ok, Serializer.render(record, include)}

  defp render(%Route{type: :index}, _action, %Ash.Page.Offset{} = page, include),
    do: {:ok, %{results: Serializer.render(page.results, include), has_more: page.more?}}

  # A paginated route answers in one shape, whether or not this request asked for a page.
  defp render(%Route{type: :index}, %{pagination: %{offset?: true}}, records, include),
    do: {:ok, %{results: Serializer.render(records, include), has_more: false}}

  defp render(%Route{type: :index}, _action, records, include),
    do: {:ok, Serializer.render(records, include)}

  defp send_etagged(conn, data) do
    body = Jason.encode_to_iodata!(data)
    etag = ~s(W/"#{body |> :erlang.phash2() |> Integer.to_string(16)}")

    conn =
      conn
      |> put_new_resp_header("cache-control", "private")
      |> Plug.Conn.put_resp_header("etag", etag)

    if etag in Plug.Conn.get_req_header(conn, "if-none-match"),
      do: conn |> Plug.Conn.send_resp(304, "") |> Plug.Conn.halt(),
      else: send_body(conn, 200, body)
  end

  defp send_error(conn, error) do
    {status, body} = Error.response(error)
    send_json(conn, status, body)
  end

  defp send_json(conn, status, data), do: send_body(conn, status, Jason.encode_to_iodata!(data))

  defp send_body(conn, status, body) do
    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.send_resp(status, body)
    |> Plug.Conn.halt()
  end

  defp put_new_resp_header(conn, key, value) do
    case Plug.Conn.get_resp_header(conn, key) do
      [] -> Plug.Conn.put_resp_header(conn, key, value)
      _ -> conn
    end
  end
end
