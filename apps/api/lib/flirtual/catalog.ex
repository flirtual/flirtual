defmodule Flirtual.Catalog do
  @moduledoc """
  Reference data and what the server offers: the files of `packages/data` (genders, games,
  reasons, …), timezones, and the server's configuration.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain]

  alias Flirtual.Catalog.{Config, Timezone}

  @entries Flirtual.Catalog.Entries.resources()

  rest do
    routes do
      base_route "/config", Config do
        get :get, route: "/", operation_id: "getConfig", cache_control: "no-cache"

        get :count_users,
          route: "/user-count",
          operation_id: "countUsers",
          cache_control: "public, max-age=3600"
      end

      base_route "/catalog/timezones", Timezone do
        index :read, operation_id: "listTimezones", cache_control: "public, max-age=86400"
      end

      for {file, resource} <- @entries do
        base_route "/catalog/#{file}", resource do
          index :list,
            operation_id: "list" <> Macro.camelize(String.replace(file, "-", "_")),
            cache_control: {Flirtual.Catalog, :cache_control, []}
        end
      end
    end
  end

  resources do
    resource Config
    resource Timezone

    for {_file, resource} <- @entries do
      resource resource
    end
  end

  @year 365 * 24 * 60 * 60
  @day 24 * 60 * 60

  @doc """
  How long a file's entries keep: a year for the current `version`, unless they're ordered by
  popularity, which changes daily; never for a stale one; a day otherwise.
  """
  def cache_control(%Ash.Query{} = query) do
    version = Ash.Query.get_argument(query, :version)

    order =
      case Ash.Query.get_argument(query, :order) do
        keys when keys in [nil, []] -> query.resource.data().endpoint().order
        keys -> Enum.map(keys, &Atom.to_string/1)
      end

    cond do
      is_nil(version) ->
        "public, max-age=#{@day}"

      version != Flirtual.Data.version() ->
        "public, no-cache"

      Enum.any?(order, &(String.trim_leading(&1, "-") == "popularity")) ->
        "public, max-age=#{@day}"

      true ->
        "public, max-age=#{@year}, immutable"
    end
  end
end
