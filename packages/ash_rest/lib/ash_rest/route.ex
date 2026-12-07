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
    :cache_control,
    :on_success,
    :read_action,
    include: [],
    __spark_metadata__: nil
  ]

  @type type :: :get | :index | :post | :patch | :put | :delete

  @type t :: %__MODULE__{
          type: type(),
          action: atom(),
          route: String.t() | nil,
          resource: Ash.Resource.t() | nil,
          path: String.t() | nil,
          description: String.t() | nil,
          operation_id: String.t() | nil,
          cache_control: String.t() | mfa() | nil,
          on_success: mfa() | nil,
          read_action: atom() | nil,
          include: list()
        }

  @doc "The path under the base route, defaulted by route type."
  def route(%__MODULE__{route: nil, type: type}) when type in [:index, :post], do: "/"
  def route(%__MODULE__{route: nil}), do: "/:id"
  def route(%__MODULE__{route: route}), do: route

  @doc """
  The read that finds the record an update or destroy runs on: the route's `read_action`, or
  the primary read. Nil for any other action, which finds no record. `AshRest.Domain`'s
  verifier refuses a `read_action` that isn't a read.
  """
  @spec finding_read(t(), Ash.Resource.Actions.action()) :: Ash.Resource.Actions.action() | nil
  def finding_read(%__MODULE__{resource: resource, read_action: nil}, %{type: type})
      when type in [:update, :destroy],
      do: Ash.Resource.Info.primary_action!(resource, :read)

  def finding_read(%__MODULE__{resource: resource, read_action: name}, %{type: type})
      when type in [:update, :destroy],
      do: Ash.Resource.Info.action(resource, name)

  def finding_read(_route, _action), do: nil

  @doc "The HTTP method the route answers."
  @spec method(t()) :: String.t()
  def method(%__MODULE__{type: type}) when type in [:get, :index], do: "GET"
  def method(%__MODULE__{type: :post}), do: "POST"
  def method(%__MODULE__{type: :patch}), do: "PATCH"
  def method(%__MODULE__{type: :put}), do: "PUT"
  def method(%__MODULE__{type: :delete}), do: "DELETE"

  @doc "The action types a route of this type may run."
  @spec action_types(type()) :: [Ash.Resource.Actions.action_type()]
  def action_types(:get), do: [:read, :action]
  def action_types(:index), do: [:read]
  def action_types(:post), do: [:create, :update, :action]
  def action_types(:patch), do: [:update, :action]
  def action_types(:put), do: [:update, :action]
  def action_types(:delete), do: [:destroy, :update, :action]

  @doc """
  The route's OpenAPI `operationId`: its own, or one read off the route in camelCase. A read
  is `get` or `list`, the resource type, then the action unless it is `:read`: `getUser`,
  `getProfileByUser`, `listPost`. A write is the action's first word, the resource type, then
  the rest of the action, with `destroy` read as `delete`: `createPost`, `deletePost`,
  `updateProfilePersonality`. Set `operation_id` where the action doesn't start with its verb.
  """
  @spec operation_id(t()) :: String.t()
  def operation_id(%__MODULE__{operation_id: id}) when is_binary(id), do: id

  def operation_id(%__MODULE__{type: type, action: action, resource: resource}) do
    type_name = Info.type(resource)

    words =
      case {type, action} do
        {:get, :read} ->
          ["get", type_name]

        {:get, action} ->
          ["get", type_name, action]

        {:index, :read} ->
          ["list", type_name]

        {:index, action} ->
          ["list", type_name, action]

        {_, :destroy} ->
          ["delete", type_name]

        {_, action} ->
          action |> to_string() |> String.split("_", parts: 2) |> List.insert_at(1, type_name)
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
