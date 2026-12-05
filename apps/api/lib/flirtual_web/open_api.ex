defmodule FlirtualWeb.OpenApi do
  @moduledoc """
  Serves AshJsonApi's OpenAPI document with what it leaves out: which fields depend on who is
  asking. A field behind a field policy that not everyone passes says who sees it, and is never
  required, since anyone else gets it omitted.
  """
  @behaviour Plug

  alias Ash.Policy.{Check, FieldPolicy}

  @domains [Flirtual.Accounts]

  @impl true
  def init(options), do: options

  @impl true
  def call(conn, _options) do
    spec =
      [domains: @domains, prefix: "/api/json", phoenix_endpoint: FlirtualWeb.Endpoint]
      |> AshJsonApi.OpenApi.spec(conn)
      |> Jason.encode!()
      |> Jason.decode!()
      |> annotate()

    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.send_resp(200, Jason.encode!(spec))
    |> Plug.Conn.halt()
  end

  defp annotate(spec) do
    Enum.reduce(resources(), spec, fn resource, spec ->
      path = [
        "components",
        "schemas",
        AshJsonApi.Resource.Info.type(resource),
        "properties",
        "attributes"
      ]

      case get_in(spec, path) do
        nil -> spec
        attributes -> put_in(spec, path, annotate(attributes, resource))
      end
    end)
  end

  defp annotate(attributes, resource) do
    restricted =
      for {name, _} <- attributes["properties"] || %{},
          audience = audience(resource, String.to_existing_atom(name)),
          into: %{},
          do: {name, audience}

    attributes
    |> Map.update(
      "properties",
      %{},
      &Map.new(&1, fn {name, schema} -> annotate_property(name, schema, restricted) end)
    )
    |> Map.update("required", nil, fn
      nil -> nil
      required -> Enum.reject(required, &Map.has_key?(restricted, &1))
    end)
  end

  defp annotate_property(name, schema, restricted) do
    case restricted do
      %{^name => audience} -> {name, describe(schema, "Only sent to #{audience}.")}
      _ -> {name, schema}
    end
  end

  # Who passes the field's policies, or nil when everyone does.
  defp audience(resource, field) do
    policies = Ash.Policy.Info.field_policies_for_field(resource, field) || []

    unless Enum.all?(policies, &everyone?/1) do
      Enum.map_join(policies, "; and ", fn %FieldPolicy{} = policy ->
        policy.description ||
          Enum.map_join(
            policy.policies,
            ", ",
            &"#{&1.type} #{Check.describe(&1.check_module, &1.check_opts)}"
          )
      end)
    end
  end

  defp everyone?(%FieldPolicy{policies: checks}) do
    Enum.any?(checks, fn check ->
      check.type == :authorize_if and check.check_module == Ash.Policy.Check.Static and
        check.check_opts[:result] == true
    end)
  end

  defp describe(schema, sentence) do
    Map.update(
      schema,
      "description",
      sentence,
      &String.replace(&1 <> " " <> sentence, "Field included by default. ", "")
    )
  end

  defp resources do
    @domains
    |> Enum.flat_map(&Ash.Domain.Info.resources/1)
    |> Enum.filter(&(AshJsonApi.Resource in Spark.extensions(&1)))
  end
end
