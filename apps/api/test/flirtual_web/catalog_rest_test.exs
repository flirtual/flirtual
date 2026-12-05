defmodule FlirtualWeb.CatalogRestTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest

  alias Flirtual.Data.Game

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Flirtual.Repo)
    :ets.delete(:popularity, Game)
    :ok
  end

  defp list(path), do: build_conn() |> get("/api/rest" <> path) |> json_response(200)
  defp ids(path), do: path |> list() |> Enum.map(& &1["id"])
  defp status(path), do: build_conn() |> get("/api/rest" <> path) |> Map.fetch!(:status)

  test "orders curated entries first by default" do
    assert ids("/relationships") == ["serious", "vr", "hookups", "friends"]
  end

  test "puts curated entries first, then the rest by name" do
    assert Enum.take(ids("/games"), 7) ==
             ["vrchat", "resonite", "chilloutvr", "roblox", "cluster", "aces_of_thunder", "after_the_fall"]
  end

  test "orders by name in the requested locale" do
    # Casual dating, Hookups, New friends, Serious dating
    assert ids("/relationships?order=name") == ["vr", "hookups", "friends", "serious"]
    # Ernsthaftes Dating, Hookups, Lockeres Dating, Neue Freundschaften
    assert ids("/relationships?order=name&locale=de") == ["serious", "hookups", "vr", "friends"]
  end

  test "reverses a key prefixed with -" do
    assert ids("/relationships?order=-curated") == ["friends", "hookups", "vr", "serious"]
    assert ids("/relationships?order=-name") == ["serious", "friends", "hookups", "vr"]
  end

  test "orders games by popularity, most popular first with -popularity" do
    :ets.insert(:popularity, {Game, %{"statik" => 100, "vrchat" => 50}})

    assert ["statik", "vrchat" | _] = ids("/games?order=-popularity&order=name")
  end

  test "refuses a key it doesn't know, or popularity for a file without it" do
    assert status("/games?order=random") == 400
    assert status("/games?order=") == 400
    assert status("/genders?order=popularity") == 400
  end

  test "sends each entry's text in the requested locale, and no server-only fields" do
    woman = "/genders?locale=de" |> list() |> Enum.find(&(&1["id"] == "woman"))
    assert %{"name" => "Frau", "plural" => _} = woman
    refute Map.has_key?(woman, "internal")

    assert %{"id" => "ca"} = "/countries" |> list() |> Enum.find(&(&1["id"] == "ca"))
  end

  # A file whose text fails to format, or that has no route, would break here.
  test "serves every file meta.json gives an endpoint, in every locale" do
    for module <- Flirtual.Data.modules(),
        function_exported?(module, :endpoint, 0),
        query <- ["", "?locale=de"] do
      assert [%{"id" => _} | _] = list("/#{module.file()}#{query}")
    end
  end

  defp cache_control(path),
    do: build_conn() |> get("/api/rest" <> path) |> Plug.Conn.get_resp_header("cache-control")

  test "caches the current data version for good, but popularity and unversioned URLs for a day" do
    version = Flirtual.Data.version()

    assert cache_control("/genders?version=#{version}") == ["public, max-age=31536000, immutable"]
    assert cache_control("/games?version=#{version}") == ["public, max-age=86400"]
    assert cache_control("/games?version=#{version}&order=name") == ["public, max-age=31536000, immutable"]
    assert cache_control("/genders") == ["public, max-age=86400"]
  end

  test "revalidates a data version it isn't serving" do
    assert cache_control("/genders?version=stale") == ["public, no-cache"]
  end

  test "refuses a locale it doesn't ship" do
    assert status("/genders?locale=xx") == 400
  end

  test "tells where the request comes from, unless Cloudflare can't" do
    config = fn country ->
      build_conn()
      |> Plug.Conn.put_req_header("cf-ipcountry", country)
      |> get("/api/rest/config")
      |> json_response(200)
    end

    assert %{"country" => "ca", "data_version" => version} = config.("CA")
    assert version == Flirtual.Data.version()
    assert %{"country" => nil} = config.("XX")
  end
end
