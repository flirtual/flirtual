defmodule AshRest.Includes do
  @moduledoc """
  `?include=` handling. A request names relationship paths, `profile.images,connections`; each
  must lie inside the resource's `includes` tree, so a client can't make the server load
  anything it didn't offer.
  """

  alias AshRest.Resource.Info

  @doc """
  Parses `?include=` against what `resource` allows, merged with what the route always
  includes. Returns the tree to load and render.
  """
  @spec parse(String.t() | nil, Ash.Resource.t(), keyword()) ::
          {:ok, keyword()} | {:error, AshRest.Error.t()}
  def parse(param, resource, always) do
    allowed = Info.includes(resource)

    param
    |> to_string()
    |> String.split(",", trim: true)
    |> Enum.reduce_while({:ok, Info.tree(always)}, fn path, {:ok, tree} ->
      segments = String.split(path, ".")

      case lookup(allowed, segments) do
        {:ok, names} ->
          {:cont, {:ok, merge(tree, nest(names))}}

        :error ->
          {:halt,
           {:error,
            %AshRest.Error{
              status: 400,
              code: "invalid_include",
              message: "#{path} can't be included",
              fields: ["include"]
            }}}
      end
    end)
  end

  @doc "Every path the resource allows, dotted, for documentation."
  def paths(resource), do: resource |> Info.includes() |> flatten([])

  @doc "The `Ash.Query.load/2` statement for a resource rendered with `tree` included."
  def load(resource, tree) do
    Info.load(resource) ++
      Enum.map(tree, fn {name, children} ->
        case Ash.Resource.Info.relationship(resource, name) do
          %{destination: destination} ->
            {name, load(destination, children)}

          nil ->
            raise ArgumentError,
                  "#{inspect(resource)} has no relationship #{inspect(name)} to include"
        end
      end)
  end

  defp lookup(_allowed, []), do: {:ok, []}

  defp lookup(allowed, [segment | rest]) do
    case Enum.find(allowed, fn {name, _} -> Atom.to_string(name) == segment end) do
      {name, children} -> with {:ok, names} <- lookup(children, rest), do: {:ok, [name | names]}
      nil -> :error
    end
  end

  defp nest([]), do: []
  defp nest([name | rest]), do: [{name, nest(rest)}]

  defp merge(left, right) do
    Keyword.merge(left, right, fn _name, l, r -> merge(l, r) end)
  end

  defp flatten(tree, prefix) do
    Enum.flat_map(tree, fn {name, children} ->
      path = prefix ++ [Atom.to_string(name)]
      [Enum.join(path, ".") | flatten(children, path)]
    end)
  end
end
