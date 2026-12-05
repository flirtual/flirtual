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

    assert Enum.sort(author["required"]) == ["email", "id", "name", "name_length", "nickname"]
    assert author["properties"]["nickname"]["type"] == ["string", "null"]
    assert author["properties"]["name"]["type"] == "string"

    assert author["properties"]["email"] == %{
             "type" => ["string", "null"],
             "description" => "Only sent to the author; null otherwise."
           }

    assert author["properties"]["posts"]["description"] == "Only sent when included."
    refute Map.has_key?(author["properties"], "unsent")
  end

  test "documents each route's parameters", %{spec: spec} do
    assert %{"get" => by_slug} = spec["paths"]["/posts/by-slug/{slug}"]
    assert [%{"name" => "slug", "in" => "path"} | _] = by_slug["parameters"]

    names = Enum.map(spec["paths"]["/posts"]["get"]["parameters"], & &1["name"])
    assert names == ["include", "limit", "offset"]
  end

  # Catches: a route missing from the document, under the wrong method, or named so that a
  # generated client's function names change or collide.
  test "each route is an operation under its method, with its operation id", %{spec: spec} do
    operations =
      for {path, methods} <- spec["paths"], {method, operation} <- methods, into: %{} do
        {"#{method} #{path}", operation["operationId"]}
      end

    assert operations == %{
             "get /authors" => "listAuthor",
             "get /authors/{id}" => "getAuthor",
             "patch /authors/{id}/nickname-from-email" => "nicknameFromEmailAuthor",
             "get /posts" => "listPostPaged",
             "post /posts" => "createPost",
             "get /posts/broken" => "getPostBroken",
             "get /posts/by-slug/{slug}" => "getPostBySlug",
             "get /posts/by-slugs" => "listPostBySlugs",
             "get /posts/featured" => "getPostFeatured",
             "get /posts/word-count" => "countWords",
             "get /posts/word-stats" => "getPostWordStats",
             "post /posts/word-count" => "wordCountPost",
             "get /posts/{id}" => "getPost",
             "patch /posts/{id}" => "updatePost",
             "delete /posts/{id}" => "destroyPost",
             "post /posts/{id}/touch" => "touchPost"
           }
  end

  # Catches: inputs under their Ash names instead of their wire names, a defaulted or
  # optional input marked required, or a path param repeated in the body.
  test "a write's body lists the action's inputs by wire name", %{spec: spec} do
    create = spec["paths"]["/posts"]["post"]["requestBody"]["content"]["application/json"]

    assert Enum.sort(Map.keys(create["schema"]["properties"])) ==
             ["author_id", "blurb", "published", "slug", "title"]

    assert Enum.sort(create["schema"]["required"]) == ["slug", "title"]

    touch = spec["paths"]["/posts/{id}/touch"]["post"]
    assert [%{"name" => "id", "in" => "path"}] = touch["parameters"]
    refute Map.has_key?(touch, "requestBody")
    assert Map.keys(touch["responses"]) |> Enum.sort() == ["204", "400", "403"]
  end

  # Catches: a generic action behind `get` documented with a body, or without its result.
  test "a generic action behind get takes query params and answers its result", %{spec: spec} do
    count = spec["paths"]["/posts/word-count"]["get"]

    assert [%{"name" => "text", "in" => "query", "required" => true}] = count["parameters"]
    refute Map.has_key?(count, "requestBody")

    assert count["responses"]["200"]["content"]["application/json"]["schema"] == %{
             "type" => "integer"
           }
  end

  test "a to-one relationship may be null, as OpenAPI 3.1 says it", %{spec: spec} do
    assert spec["openapi"] == "3.1.0"

    assert spec["components"]["schemas"]["post"]["properties"]["author"]["anyOf"] == [
             %{"$ref" => "#/components/schemas/author"},
             %{"type" => "null"}
           ]
  end

  # Catches: a NewType documented as an empty schema instead of as its subtype.
  test "a NewType field is documented as its subtype, with its constraints", %{spec: spec} do
    assert spec["components"]["schemas"]["post"]["properties"]["slug"] == %{
             "type" => "string",
             "pattern" => "^[a-z-]+$"
           }
  end
end
