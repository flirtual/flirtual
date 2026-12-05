defmodule AshRest.OpenApiTest do
  use ExUnit.Case, async: true

  import Plug.Test

  alias AshRest.Test.Router

  setup_all do
    conn = conn(:get, "/open_api") |> Router.call([])
    %{spec: Jason.decode!(conn.resp_body)}
  end

  test "states which author fields every viewer gets", %{spec: spec} do
    author = spec["components"]["schemas"]["author"]

    assert Enum.sort(author["required"]) == ["id", "name", "name_length", "nickname"]
    assert author["properties"]["nickname"]["nullable"] == true
    assert author["properties"]["email"]["description"] == "Only sent to the author."
    assert author["properties"]["posts"]["description"] == "Only sent when included."
    refute Map.has_key?(author["properties"], "unsent")
  end

  test "documents each route's parameters", %{spec: spec} do
    assert %{"get" => by_slug} = spec["paths"]["/posts/by-slug/{slug}"]
    assert [%{"name" => "slug", "in" => "path"} | _] = by_slug["parameters"]

    names = Enum.map(spec["paths"]["/posts"]["get"]["parameters"], & &1["name"])
    assert names == ["include", "limit", "offset"]
  end

  # Catches: a NewType documented as an empty schema instead of as its subtype.
  test "a NewType field is documented as its subtype, with its constraints", %{spec: spec} do
    assert spec["components"]["schemas"]["post"]["properties"]["slug"] == %{
             "type" => "string",
             "pattern" => "^[a-z-]+$"
           }
  end
end
