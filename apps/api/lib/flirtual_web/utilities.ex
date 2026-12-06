defmodule FlirtualWeb.Utilities do
  import Flirtual.Utilities

  import Plug.Conn
  import Phoenix.Controller

  alias Flirtual.Brand

  def split_to_atom_list(value, separator \\ ",")
  def split_to_atom_list(nil, _), do: []
  def split_to_atom_list("", _), do: []

  def split_to_atom_list(value, separator) when is_binary(value) do
    value |> String.split(separator) |> Enum.map(&to_atom(&1))
  end

  def split_to_atom_list(_, _), do: []

  # Query strings carry lists as comma-separated values.
  def split_list_params(params, keys) do
    Enum.reduce(keys, params, fn key, params ->
      case params do
        %{^key => value} when is_binary(value) ->
          Map.put(params, key, String.split(value, ",", trim: true))

        _ ->
          params
      end
    end)
  end

  defp cache_control_duration_to_seconds(duration) do
    duration
    |> Enum.reduce(0, fn
      {:second, val}, acc -> acc + val
      {:minute, val}, acc -> acc + val * 60
      {:hour, val}, acc -> acc + val * 3600
      {:day, val}, acc -> acc + val * 86_400
      _, acc -> acc
    end)
  end

  @cache_control_duration_directives [
    "max-age",
    "s-maxage",
    "stale-while-revalidate",
    "stale-if-error",
    "max-stale"
  ]

  defp cache_control_format_option({key, value}) when key in @cache_control_duration_directives do
    "#{key}=#{cache_control_duration_to_seconds(value)}"
  end

  defp cache_control_format_option({key, value}) do
    "#{key}=#{value}"
  end

  defp cache_control_format_option(key) when is_atom(key), do: Atom.to_string(key)
  defp cache_control_format_option(key) when is_binary(key), do: key

  defp exclude_cache?(conn) do
    tags = get_in(conn.assigns, [:session, :user, :tags]) || []
    :admin in tags or :moderator in tags
  end

  def cache_control(conn, options \\ []) do
    options =
      if exclude_cache?(conn) and not Enum.member?(options, :always) do
        [:private, :"no-cache", :"no-store"]
      else
        options -- [:always]
      end

    conn
    |> put_resp_header(
      "cache-control",
      options
      |> Enum.map(&cache_control_format_option/1)
      |> Enum.join(", ")
    )
  end

  def json_with_etag(conn, term) do
    etag = ~s[W/"#{term |> :erlang.phash2() |> Integer.to_string(16)}"]

    cache_control =
      get_resp_header(conn, "cache-control")
      |> List.first() || "private"

    conn =
      conn
      |> put_resp_header("cache-control", cache_control)
      |> put_resp_header("etag", etag)

    if etag in get_req_header(conn, "if-none-match") do
      send_resp(conn, 304, "")
    else
      json(conn, term)
    end
  end

  def get_conn_ip(conn) do
    connecting_ip =
      conn
      |> get_req_header("cf-connecting-ip")
      |> List.first()

    if connecting_ip do
      connecting_ip
    else
      conn.remote_ip
      |> :inet_parse.ntoa()
      |> to_string()
    end
  end

  @doc "Where a request comes from, as `Flirtual.Accounts.Login` records it."
  def origin(conn),
    do: %{ip: get_conn_ip(conn), region: get_conn_region(conn), platform: get_conn_platform(conn)}

  def get_conn_region(conn) do
    region =
      conn
      |> get_req_header("cf-region")
      |> List.first()

    country =
      conn
      |> get_req_header("cf-ipcountry")
      |> List.first()

    case {region, country} do
      {_, "XX"} -> "Unknown"
      {_, "T1"} -> "Tor"
      {nil, nil} -> nil
      {nil, country} -> country
      {region, nil} -> region
      {region, country} -> "#{region}, #{country}"
    end
  end

  @doc "The request's country as a lowercase ISO 3166 code, or nil when Cloudflare can't tell."
  def get_conn_country(conn) do
    case get_req_header(conn, "cf-ipcountry") do
      [country | _] when country not in ["XX", "T1"] -> String.downcase(country)
      _ -> nil
    end
  end

  def get_conn_platform(conn) do
    user_agent =
      conn
      |> get_req_header("user-agent")
      |> List.first()
      |> to_string()
      |> String.downcase()

    brand = Brand.name() |> String.downcase()

    cond do
      String.contains?(user_agent, brand <> "-vision") ->
        "vision"

      String.contains?(user_agent, brand <> "-native") ->
        if(String.contains?(user_agent, "android"), do: "android", else: "ios")

      true ->
        "web"
    end
  end
end
