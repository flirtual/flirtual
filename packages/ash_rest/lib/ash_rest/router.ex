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

  ## Telemetry

  Once a request matches a route, `[:ash_rest, :router, :matched]` is executed with the
  `:conn`, the `:resource`, the `:action` and the `:route`: the route's path template under
  where the router is mounted (`/api/rest/posts/:id`). Phoenix only knows the `forward`, so this
  is how tracing names a request for its route, as `OpentelemetryPhoenix` does for Phoenix's
  own routes.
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
  def call(conn, options) do
    conn = Plug.Conn.fetch_query_params(conn)

    cond do
      conn.method == "GET" && options[:open_api] && conn.path_info == segments(options[:open_api]) ->
        send_json(conn, 200, AshRest.OpenApi.spec(options, mount_path(conn)))

      match = match(options[:domains], conn.method, conn.path_info) ->
        {route, path_params} = match
        matched(conn, route)

        case run(route, Route.fields(route, path_params), conn, options) do
          {:written, result, answer} ->
            conn = on_success(conn, route, result)
            respond(conn, answer.(conn))

          answer ->
            respond(conn, answer)
        end

      true ->
        send_error(conn, Error.not_found())
    end
  end

  # A read answers with an `ETag`; a write with its own status, or no content.
  defp respond(conn, {:ok, data}), do: send_etagged(conn, data)

  defp respond(conn, {:ok, data, cache_control}) when is_binary(cache_control),
    do: conn |> Plug.Conn.put_resp_header("cache-control", cache_control) |> send_etagged(data)

  defp respond(conn, {:ok, status, data}), do: send_json(conn, status, data)
  defp respond(conn, :no_content), do: conn |> Plug.Conn.send_resp(204, "") |> Plug.Conn.halt()
  defp respond(conn, {:error, error}), do: send_error(conn, error)

  defp matched(conn, %Route{} = route) do
    :telemetry.execute([:ash_rest, :router, :matched], %{}, %{
      conn: conn,
      resource: route.resource,
      action: route.action,
      route: mount_path(conn) <> route.path
    })
  end

  defp on_success(conn, %Route{on_success: nil}, _result), do: conn

  defp on_success(conn, %Route{on_success: {module, function, args}}, result),
    do: apply(module, function, [conn, result | args])

  # Each domain matches its own routes, compiled by `AshRest.Domain.Persisters.DefineRouter`,
  # and the most specific of their matches wins; between equals, the domain listed first.
  defp match(domains, method, path_info) do
    domains
    |> Enum.flat_map(fn domain ->
      case domain.rest_match_route(method, path_info) do
        {:ok, route, params} -> [{route, params}]
        :error -> []
      end
    end)
    |> Enum.sort(fn {left, _}, {right, _} -> Route.more_specific?(left, right) end)
    |> List.first()
  end

  defp segments(path), do: String.split(path, "/", trim: true)

  # Where Phoenix's `forward` mounted the router, for the paths in the OpenAPI document.
  defp mount_path(%Plug.Conn{script_name: []}), do: ""
  defp mount_path(%Plug.Conn{script_name: segments}), do: "/" <> Enum.join(segments, "/")

  # An array argument takes every value its query parameter is given, as OpenAPI's default
  # form style sends an array (`?slugs=a&slugs=b`); Plug keeps only the last.
  defp query_params(conn, action) do
    arrays =
      for %{type: {:array, _}, public?: true, name: name} <- action.arguments, do: to_string(name)

    lists =
      conn.query_string
      |> URI.query_decoder()
      |> Enum.filter(fn {key, _value} -> key in arrays end)
      |> Enum.group_by(fn {key, _value} -> key end, fn {_key, value} -> value end)

    Map.merge(conn.query_params, lists)
  end

  defp run(%Route{type: type, resource: resource} = route, path_params, conn, _options)
       when type in [:get, :index] do
    case Info.action(resource, route.action) do
      %{type: :action} = action -> compute(route, action, path_params, conn)
      action -> read_route(route, action, path_params, conn)
    end
  end

  defp run(%Route{resource: resource} = route, path_params, conn, options) do
    action = Info.action(resource, route.action)

    with {:ok, body} <- body(conn, route, action, options[:max_body_length]),
         {:ok, include} <- Includes.parse(conn.query_params["include"], resource, route.include) do
      write(route, action, listed(body, resource, action, conn), path_params, include, conn)
    end
  end

  # A generic action behind `get` takes its inputs from the query and the path, and answers
  # like a read, with an `ETag`.
  defp compute(%Route{resource: resource} = route, action, path_params, conn) do
    inputs = Map.merge(Map.drop(query_params(conn, action), @reserved), path_params)

    with {:ok, include} <- Includes.parse(conn.query_params["include"], resource, route.include) do
      resource
      |> Ash.ActionInput.for_action(action.name, inputs, options(conn))
      |> computed(route, action, include, conn)
    end
  end

  defp computed(input, route, action, include, conn) do
    case Ash.run_action(input) do
      {:ok, result} -> cached(route, input, rendered_result(action, result, include, conn))
      {:error, error} -> {:error, error}
    end
  end

  defp read_route(%Route{resource: resource} = route, action, path_params, conn) do
    params = Map.merge(Map.drop(query_params(conn, action), @reserved), path_params)
    {arguments, filter} = split_arguments(action, params)
    # Query parameters only reach the action as arguments; path params may also filter.
    filter = Map.take(filter, Map.keys(path_params))

    with {:ok, include} <- Includes.parse(conn.query_params["include"], resource, route.include),
         {:ok, query} <- query(route, action, arguments, filter, include, conn),
         {:ok, result} <- read(route, query),
         {:ok, data} <- render(route, action, result, include) do
      cached(route, query, data)
    end
  end

  # A route's own `Cache-Control`, worked out from the query or input when it names a function.
  defp cached(%Route{cache_control: nil}, _subject, data), do: {:ok, data}

  defp cached(%Route{cache_control: value}, _subject, data) when is_binary(value),
    do: {:ok, data, value}

  defp cached(%Route{cache_control: {module, function, args}}, subject, data),
    do: {:ok, data, apply(module, function, [subject | args])}

  defp write(
         %Route{resource: resource},
         %{type: :action} = action,
         body,
         path_params,
         include,
         conn
       ) do
    resource
    |> Ash.ActionInput.for_action(action.name, Map.merge(body, path_params), options(conn))
    |> Ash.run_action()
    |> case do
      :ok ->
        {:written, nil, fn _conn -> :no_content end}

      {:ok, nil} ->
        {:written, nil, fn _conn -> :no_content end}

      {:ok, result} ->
        {:written, result, &{:ok, 200, rendered_result(action, result, include, &1)}}

      {:error, error} ->
        {:error, error}
    end
  end

  defp write(
         %Route{resource: resource} = route,
         %{type: :create} = action,
         body,
         path_params,
         include,
         conn
       ) do
    include = answer_include(route, include)

    resource
    |> Ash.Changeset.for_create(action.name, Map.merge(body, path_params), options(conn))
    |> Ash.create(load: Includes.load(resource, include))
    |> case do
      {:ok, record} ->
        {:written, record, fn _conn -> {:ok, 201, answer(route, record, include)} end}

      {:error, error} ->
        {:error, error}
    end
  end

  defp write(
         %Route{resource: resource} = route,
         %{type: :update} = action,
         body,
         path_params,
         include,
         conn
       ) do
    include = answer_include(route, include)

    with {:ok, changeset} <- changeset_for_found(route, action, body, path_params, conn),
         :ok <- authorized(changeset, conn),
         {:ok, record} <- Ash.update(changeset, load: Includes.load(resource, include)) do
      {:written, record, fn _conn -> {:ok, 200, answer(route, record, include)} end}
    end
  end

  defp write(route, %{type: :destroy} = action, body, path_params, _include, conn) do
    with {:ok, changeset} <- changeset_for_found(route, action, body, path_params, conn),
         :ok <- authorized(changeset, conn),
         :ok <- Ash.destroy(changeset) do
      {:written, nil, fn _conn -> :no_content end}
    end
  end

  # Ash answers a changeset's errors before it authorizes it, and they are worked out from the
  # stored record: an actor the write would refuse could still learn from them, as whether a
  # guess at the record's password was right. So an invalid changeset is authorized here first.
  # A valid one is authorized as it runs.
  defp authorized(%Ash.Changeset{valid?: true}, _conn), do: :ok

  defp authorized(changeset, conn) do
    case Ash.can(changeset, Ash.PlugHelpers.get_actor(conn),
           tenant: Ash.PlugHelpers.get_tenant(conn),
           return_forbidden_error?: true
         ) do
      {:ok, false, error} -> {:error, error}
      {:error, error} -> {:error, error}
      _allowed -> :ok
    end
  end

  # A route that answers with a relationship loads only that.
  defp answer_include(%Route{answer: relationship}, _include)
       when is_atom(relationship) and not is_nil(relationship),
       do: [{relationship, []}]

  defp answer_include(_route, include), do: include

  defp answer(%Route{answer: nil}, record, include), do: Serializer.render(record, include)

  defp answer(%Route{answer: fields}, record, _include) when is_list(fields),
    do: record |> Serializer.render([]) |> Map.take(fields)

  defp answer(%Route{answer: relationship}, record, _include),
    do: record |> Map.fetch!(relationship) |> Serializer.render([])

  # Path params that aren't arguments name the record: as arguments of the read that finds it,
  # or else as attributes it must match. The rest are the action's inputs.
  defp changeset_for_found(route, action, body, path_params, conn) do
    read = Route.finding_read(route, action)
    {arguments, naming} = split_arguments(action, path_params)
    {read_arguments, filter} = split_arguments(read, naming)

    with {:ok, record} <- find(route.resource, read, read_arguments, filter, conn) do
      {:ok,
       Ash.Changeset.for_action(record, action.name, Map.merge(body, arguments), options(conn))}
    end
  end

  # The record a write runs on: the one the path names, if the actor may read it. The write
  # gets it as stored, since the actor's read hides the fields they may not see, and an action
  # may still check or change those; its own policies decide what the actor may do.
  defp find(resource, read, read_arguments, filter, conn) do
    resource
    |> Ash.Query.for_read(read.name, read_arguments, options(conn))
    |> Ash.Query.filter_input(filter)
    |> Ash.read_one()
    |> case do
      {:ok, nil} -> {:error, Error.not_found()}
      {:ok, record} -> stored(record, conn)
      error -> error
    end
  end

  defp stored(%resource{} = record, conn) do
    primary_key = Map.take(record, Ash.Resource.Info.primary_key(resource))

    case Ash.get(resource, primary_key,
           authorize?: false,
           tenant: Ash.PlugHelpers.get_tenant(conn)
         ) do
      {:ok, record} -> {:ok, record}
      error -> error
    end
  end

  defp rendered_result(action, result, include, conn) do
    case result do
      # A union answers as its member alone, as the OpenAPI document's `oneOf` describes it.
      %Ash.Union{type: type, value: value} ->
        member = Keyword.fetch!(action.constraints[:types], type)

        rendered_result(
          %{returns: member[:type], constraints: member[:constraints]},
          value,
          include,
          conn
        )

      %resource{} = record ->
        if Info.resource?(resource),
          do: render_loaded(record, include, conn),
          else: dump(action, result)

      [%resource{} | _] = records ->
        if Info.resource?(resource),
          do: render_loaded(records, include, conn),
          else: dump(action, result)

      %{} = map when not is_struct(map) ->
        typed_map(action.returns, action.constraints, map, conn)

      _ ->
        dump(action, result)
    end
  end

  # A map with typed fields answers field by field, so the records among them render as their
  # resource does; any other field answers as its type stores it. A field is read by its atom
  # or its string key, as `Ash.Type.Map` takes either. One without a value is null in a struct,
  # which the OpenAPI document answers with every field, and left out of a map.
  defp typed_map(type, constraints, map, conn) do
    struct? = Ash.Type.get_type(type) == Ash.Type.Struct

    case constraints[:fields] do
      nil ->
        dump(%{returns: type, constraints: constraints}, map)

      fields ->
        for {name, field} <- fields,
            value <- [Map.get(map, name, Map.get(map, to_string(name)))],
            struct? or value != nil,
            into: %{} do
          field = %{returns: field[:type], constraints: field[:constraints] || []}
          {name, rendered_result(field, value, [], conn)}
        end
    end
  end

  # Anything else answers as its declared return type stores it, so a typed struct is a plain map.
  defp dump(%{returns: type, constraints: constraints}, result) do
    case Ash.Type.dump_to_embedded(type, result, constraints || []) do
      {:ok, dumped} -> dumped
      :error -> raise ArgumentError, "can't dump #{inspect(result)} as #{inspect(type)}"
      {:error, error} -> raise ArgumentError, "can't dump #{inspect(result)}: #{inspect(error)}"
    end
  end

  defp render_loaded(records, include, conn) do
    resource = records |> List.wrap() |> hd() |> Map.fetch!(:__struct__)

    records
    |> Ash.load!(Includes.load(resource, include), options(conn))
    |> Serializer.render(include)
  end

  defp options(conn) do
    [
      actor: Ash.PlugHelpers.get_actor(conn),
      tenant: Ash.PlugHelpers.get_tenant(conn),
      context: Ash.PlugHelpers.get_context(conn) || %{}
    ]
  end

  defp split_arguments(action, params),
    do: Map.split(params, Enum.map(action.arguments, &to_string(&1.name)))

  # The JSON object a write was sent, or, for a route with a `body`, that input's value.
  defp body(conn, route, action, max_length) do
    conn =
      case conn.body_params do
        %Plug.Conn.Unfetched{} ->
          Plug.Parsers.call(
            conn,
            Plug.Parsers.init(
              parsers: [
                :json,
                {:multipart, multipart_to_params: {AshRest.Multipart, :to_params, []}}
              ],
              json_decoder: Jason,
              pass: ["*/*"],
              length: max_length
            )
          )

        _ ->
          conn
      end

    case {route.body, conn.body_params} do
      {nil, %{"_json" => _}} ->
        {:error, %Error{status: 400, code: "invalid_body"}}

      {nil, params} ->
        {:ok, params}

      {input, %{"_json" => value}} ->
        {:ok, %{to_string(input) => value}}

      # Ash would read an object's keys as the list's items.
      {input, params} ->
        if array_input?(route.resource, action, input),
          do: {:error, %Error{status: 400, code: "invalid_body"}},
          else: {:ok, %{to_string(input) => params}}
    end
  end

  defp array_input?(resource, action, name) do
    case Enum.find(action.arguments, &(&1.name == name)) ||
           Ash.Resource.Info.attribute(resource, name) do
      %{type: {:array, _}} -> true
      _input -> false
    end
  end

  # A multipart body sends a one-item array as one part, which reads as the item alone.
  defp listed(body, resource, action, conn) do
    if multipart?(conn) do
      arrays = array_inputs(resource, action)

      Map.new(body, fn
        {name, value} when not is_list(value) -> {name, wrap(name in arrays, value)}
        pair -> pair
      end)
    else
      body
    end
  end

  defp wrap(true, value), do: [value]
  defp wrap(false, value), do: value

  defp multipart?(conn) do
    case Plug.Conn.get_req_header(conn, "content-type") do
      ["multipart/form-data" <> _ | _] -> true
      _ -> false
    end
  end

  defp array_inputs(resource, action) do
    arguments = for %{type: {:array, _}, name: name} <- action.arguments, do: to_string(name)

    attributes =
      for name <- Map.get(action, :accept) || [],
          %{type: {:array, _}} <- [Info.attribute(resource, name)],
          do: to_string(name)

    arguments ++ attributes
  end

  defp read(%Route{type: :get}, query), do: Ash.read_one(query)
  defp read(%Route{type: :index}, query), do: Ash.read(query)

  defp query(route, action, arguments, filter, include, conn) do
    query =
      route.resource
      |> Ash.Query.for_read(action.name, arguments, options(conn))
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

    # Policies refuse a request without an actor as any other; it wants someone signed in.
    if status == 403 and is_nil(Ash.PlugHelpers.get_actor(conn)) and
         Enum.all?(body.errors, &(&1.code == "forbidden")) do
      {status, body} = Error.response(Error.unauthenticated())
      send_json(conn, status, body)
    else
      send_json(conn, status, body)
    end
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
