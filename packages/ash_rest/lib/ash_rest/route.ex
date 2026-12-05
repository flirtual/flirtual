defmodule AshRest.Route do
  @moduledoc "A route in `AshRest.Domain`, completed with its resource and full path by `AshRest.Domain.Info.routes/1`."

  alias AshRest.Resource.Info

  defstruct [
    :type,
    :action,
    :route,
    :resource,
    :path,
    :description,
    :operation_id,
    include: [],
    __spark_metadata__: nil
  ]

  @type type :: :get | :index | :post | :patch | :delete

  @type t :: %__MODULE__{
          type: type(),
          action: atom(),
          route: String.t() | nil,
          resource: Ash.Resource.t() | nil,
          path: String.t() | nil,
          description: String.t() | nil,
          operation_id: String.t() | nil,
          include: list()
        }

  @doc "The path under the base route, defaulted by route type."
  def route(%__MODULE__{route: nil, type: type}) when type in [:index, :post], do: "/"
  def route(%__MODULE__{route: nil}), do: "/:id"
  def route(%__MODULE__{route: route}), do: route

  @doc "The HTTP method the route answers."
  @spec method(t()) :: String.t()
  def method(%__MODULE__{type: type}) when type in [:get, :index], do: "GET"
  def method(%__MODULE__{type: :post}), do: "POST"
  def method(%__MODULE__{type: :patch}), do: "PATCH"
  def method(%__MODULE__{type: :delete}), do: "DELETE"

  @doc "The action types a route of this type may run."
  @spec action_types(type()) :: [Ash.Resource.Actions.action_type()]
  def action_types(:get), do: [:read, :action]
  def action_types(:index), do: [:read]
  def action_types(:post), do: [:create, :action]
  def action_types(:patch), do: [:update, :action]
  def action_types(:delete), do: [:destroy, :action]

  @doc """
  The route's OpenAPI `operationId`: its own, or the verb and the resource type in camelCase.
  The verb is `get` or `list` for reads and the action's name otherwise, and a read other than
  `:read` adds its name: `getUser`, `getProfileByUser`, `listPost`, `createPost`,
  `respondProspect`.
  """
  @spec operation_id(t()) :: String.t()
  def operation_id(%__MODULE__{operation_id: id}) when is_binary(id), do: id

  def operation_id(%__MODULE__{type: type, action: action, resource: resource}) do
    type_name = Info.type(resource)

    words =
      case {type, action} do
        {:get, :read} -> ["get", type_name]
        {:get, action} -> ["get", type_name, action]
        {:index, :read} -> ["list", type_name]
        {:index, action} -> ["list", type_name, action]
        {_, action} -> [action, type_name]
      end

    <<first::utf8, rest::binary>> = Enum.map_join(words, &Macro.camelize(to_string(&1)))
    String.downcase(<<first::utf8>>) <> rest
  end

  @doc "The names of the path's `:params`."
  def params(%__MODULE__{path: path}) do
    for ":" <> name <- String.split(path, "/", trim: true), do: name
  end
end

defmodule AshRest.BaseRoute do
  @moduledoc "A path prefix in `AshRest.Domain` and the routes under it."
  defstruct [:route, :resource, routes: [], __spark_metadata__: nil]
end
