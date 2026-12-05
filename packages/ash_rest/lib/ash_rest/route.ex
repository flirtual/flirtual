defmodule AshRest.Route do
  @moduledoc "A route in `AshRest.Domain`, completed with its resource and full path by `AshRest.Domain.Info.routes/1`."

  defstruct [
    :type,
    :action,
    :route,
    :resource,
    :path,
    :description,
    include: [],
    __spark_metadata__: nil
  ]

  @type t :: %__MODULE__{
          type: :get | :index,
          action: atom(),
          route: String.t() | nil,
          resource: Ash.Resource.t() | nil,
          path: String.t() | nil,
          description: String.t() | nil,
          include: list()
        }

  @doc "The path under the base route, defaulted by route type."
  def route(%__MODULE__{route: nil, type: :get}), do: "/:id"
  def route(%__MODULE__{route: nil, type: :index}), do: "/"
  def route(%__MODULE__{route: route}), do: route

  @doc "The names of the path's `:params`."
  def params(%__MODULE__{path: path}) do
    for ":" <> name <- String.split(path, "/", trim: true), do: name
  end
end

defmodule AshRest.BaseRoute do
  @moduledoc "A path prefix in `AshRest.Domain` and the routes under it."
  defstruct [:route, :resource, routes: [], __spark_metadata__: nil]
end
