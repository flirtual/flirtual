defmodule Flirtual.Catalog.Entry do
  @moduledoc """
  A served file of `packages/data` as a resource: `use Flirtual.Catalog.Entry, data:
  Flirtual.Data.Gender` gives it the file's fields from its JSON Schema, its text, and a `:list`
  read in a locale and order.
  """

  defmacro __using__(options) do
    data = Macro.expand(options[:data], __CALLER__)

    quote bind_quoted: [data: data] do
      use Ash.Resource,
        domain: Flirtual.Catalog,
        data_layer: Ash.DataLayer.Simple,
        authorizers: [Ash.Policy.Authorizer],
        extensions: [AshRest.Resource]

      @moduledoc "An entry of `#{data.file()}.json`, with its text in the requested locale."

      @order data.endpoint().order
             |> Enum.map(&String.trim_leading(&1, "-"))
             |> Enum.flat_map(&[String.to_atom(&1), String.to_atom("-" <> &1)])

      @data data

      @doc "The `packages/data` module the entries come from."
      def data, do: @data

      actions do
        read :read do
          primary? true
          manual {Flirtual.Catalog.Entry.Read, data: data}
        end

        read :list do
          description "Every entry of `#{data.file()}.json`."

          argument :locale, :string,
            description: "The locale of the entries' text; the default locale's by default."

          argument :order, {:array, :atom},
            constraints: [items: [one_of: @order]],
            description:
              "Keys to sort by, each breaking ties in the one before, `-` reversing one. Defaults to `#{Enum.join(data.endpoint().order, ",")}`."

          argument :version, :string,
            description:
              "The `data_version` from `getConfig`. While it's current, the answer can be cached for a year."

          manual {Flirtual.Catalog.Entry.Read, data: data}
        end
      end

      policies do
        policy action_type(:read) do
          authorize_if always()
        end
      end

      attributes do
        attribute :id, :string, primary_key?: true, allow_nil?: false, public?: true

        for {name, schema} <- data.schema()["properties"], name != "internal" do
          {type, constraints} = Flirtual.Catalog.Entry.type(schema)

          attribute String.to_atom(name), type,
            constraints: constraints,
            allow_nil?: name not in Map.get(data.schema(), "required", []),
            public?: true
        end

        # Text every entry has in the default locale, which fills in for the others, is never null.
        for name <- data.texts() do
          attribute name, :string,
            allow_nil?: not Enum.all?(data.all(), &is_binary(Map.get(&1, name))),
            public?: true
        end
      end
    end
  end

  @doc """
  Creates the resource for a file, named for its type: `Flirtual.Data.Gender` (`genders.json`)
  gets `Flirtual.Catalog.Gender`.
  """
  def create(data, env) do
    resource = Module.concat(Flirtual.Catalog, data |> Module.split() |> List.last())

    Module.create(
      resource,
      quote(do: use(Flirtual.Catalog.Entry, data: unquote(data))),
      Macro.Env.location(env)
    )

    resource
  end

  @doc "The Ash type and constraints for a field's JSON Schema."
  def type(%{"enum" => values}) when is_list(values) do
    if Enum.all?(values, &is_integer/1),
      do: {:integer, min: Enum.min(values), max: Enum.max(values)},
      else: {:atom, one_of: Enum.map(values, &String.to_atom/1)}
  end

  def type(%{"type" => "array", "items" => items}) do
    {type, constraints} = type(items)
    {{:array, type}, items: constraints}
  end

  def type(%{"type" => "string"}), do: {:string, []}
  def type(%{"type" => "boolean"}), do: {:boolean, []}
  def type(%{"type" => "integer"}), do: {:integer, []}
  def type(%{"type" => "number"}), do: {:float, []}
end
