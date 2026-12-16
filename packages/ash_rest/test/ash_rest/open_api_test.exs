defmodule AshRest.OpenApiTest do
  use ExUnit.Case, async: true

  import Plug.Test

  alias AshRest.Test.Router

  setup_all do
    conn = conn(:get, "/open_api") |> Router.call([])
    %{spec: Jason.decode!(conn.resp_body)}
  end

  # Catches: a relationship documented though no request may include it, so a generated client
  # promises a field that never arrives.
  test "documents only the relationships a request may include", %{spec: spec} do
    post = spec["components"]["schemas"]["post"]["properties"]

    assert post["author"]["description"] == "Only sent when included."
    refute Map.has_key?(post, "editor")
  end

  # Catches: a second resource under a taken schema name silently replacing the first.
  test "refuses two resources under one schema name" do
    assert_raise ArgumentError, ~r/both type "clash"/, fn ->
      AshRest.OpenApi.spec([otp_app: :ash_rest, domains: [AshRest.Test.Clash]], "")
    end
  end

  # Catches: a delete's body inputs left out of the document, though the route reads them.
  test "a delete's body lists its inputs", %{spec: spec} do
    purge = spec["paths"]["/posts/{id}/purge"]["delete"]["requestBody"]

    assert purge["content"]["application/json"]["schema"]["required"] == ["reason"]
  end

  # Catches: a write that names its answer documented as answering with the whole record.
  test "a write's answer is described as what it names", %{spec: spec} do
    answer = &spec["paths"][&1][&2]["responses"]["200"]["content"]["application/json"]["schema"]

    assert {answer.("/authors/{id}/posts", "patch"), answer.("/authors/{id}/tags", "put")} ==
             {%{"type" => "array", "items" => %{"$ref" => "#/components/schemas/post"}},
              %{
                "type" => "object",
                "properties" => %{"nickname" => %{"type" => ["string", "null"]}},
                "required" => ["nickname"],
                "additionalProperties" => false
              }}
  end

  # Catches: a route's `body` input described inside an object, as the router no longer takes it.
  test "a route's body is described as its one input", %{spec: spec} do
    assert spec["paths"]["/authors/{id}/tags"]["put"]["requestBody"] == %{
             "required" => true,
             "content" => %{
               "application/json" => %{
                 "schema" => %{"type" => "array", "items" => %{"type" => "string"}}
               }
             }
           }
  end

  # Catches: the id a logged error is answered with missing from the error schema.
  test "an error may carry the id it was logged under", %{spec: spec} do
    error = spec["components"]["schemas"]["errors"]["properties"]["errors"]["items"]

    assert error["properties"]["id"]["type"] == "string"
    refute "id" in error["required"]
  end

  test "states which author fields every viewer gets", %{spec: spec} do
    author = spec["components"]["schemas"]["author"]

    assert Enum.sort(author["required"]) == [
             "id",
             "is_actor",
             "name",
             "name_length",
             "nickname"
           ]

    assert author["properties"]["nickname"]["type"] == ["string", "null"]
    assert author["properties"]["name"]["type"] == "string"

    assert author["properties"]["email"] == %{
             "type" => ["string", "null"],
             "description" => "Only sent to the author."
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

  # Catches: a record in a union described as a bare object, so a client can't tell its fields.
  test "a union is one of its members, a record by its schema", %{spec: spec} do
    assert %{"oneOf" => [%{"$ref" => "#/components/schemas/author"}, %{"type" => "object"}]} =
             spec["paths"]["/authors/find"]["post"]["responses"]["200"]["content"][
               "application/json"
             ]["schema"]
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
             "patch /authors/{id}/nickname-from-email" => "nicknameAuthorFromEmail",
             "patch /authors/{id}/posts" => "editAuthorPosts",
             "put /authors/{id}/tags" => "tagAuthor",
             "post /authors/sign-in" => "signAuthorIn",
             "post /authors/find" => "findAuthor",
             "get /authors/directory" => "getAuthorDirectory",
             "get /posts" => "listPostPaged",
             "post /posts" => "createPost",
             "get /posts/broken" => "getPostBroken",
             "get /posts/mine" => "listPostMine",
             "get /posts/by-slug/{slug}" => "getPostBySlug",
             "get /posts/by-slugs" => "listPostBySlugs",
             "get /posts/featured" => "getPostFeatured",
             "get /posts/word-count" => "countWords",
             "get /posts/word-stats" => "getPostWordStats",
             "get /posts/word-ends" => "getPostWordEnds",
             "post /posts/word-count" => "wordPostCount",
             "post /posts/file-names" => "filePostNames",
             "get /posts/{id}" => "getPost",
             "patch /posts/{id}" => "updatePost",
             "delete /posts/{id}" => "deletePost",
             "post /posts/{id}/touch" => "touchPost",
             "patch /posts/{id}/pin" => "pinPost",
             "delete /posts/{id}/purge" => "purgePost",
             "get /members/{reference}" => "getMemberByReference",
             "get /articles/{post_id}" => "getArticle",
             "patch /articles/{post_id}" => "updateArticle",
             "patch /members/{reference}" => "renameMember",
             "delete /members/{reference}" => "deleteMember",
             "put /members/{reference}/name" => "setMemberName",
             "delete /members/{reference}/name" => "clearMemberName",
             "post /members/{reference}/nicknames" => "addMemberNickname"
           }
  end

  # Catches: a map a relationship is managed with described as any object, so a generated client
  # takes anything; or a map nothing manages given another action's inputs.
  test "a managed map takes the inputs of the action it reaches", %{spec: spec} do
    body =
      spec["paths"]["/authors/{id}/posts"]["patch"]["requestBody"]["content"]["application/json"][
        "schema"
      ]["properties"]

    assert {body["posts"]["items"]["properties"] |> Map.keys() |> Enum.sort(),
            body["posts"]["items"]["additionalProperties"], body["notes"]} ==
             {["published", "summary", "title"], false, %{"type" => ["object", "null"]}}
  end

  # Catches: a write's path param typed as the attribute it shares a name with, rather than as
  # the argument of the read that finds the record.
  # Catches: a base route's `param` documented under the primary key's name, or untyped.
  test "a base route's param is documented by its own name, typed as the primary key",
       %{spec: spec} do
    for method <- ["get", "patch"] do
      [param | _] = spec["paths"]["/articles/{post_id}"][method]["parameters"]

      assert param == %{
               "name" => "post_id",
               "in" => "path",
               "required" => true,
               "schema" => %{"type" => "string", "format" => "uuid"}
             }
    end
  end

  test "a write's path param is typed as the argument its record is found by", %{spec: spec} do
    for method <- ["patch", "delete"] do
      [param] = spec["paths"]["/members/{reference}"][method]["parameters"]

      assert param["schema"] == %{
               "oneOf" => [
                 %{"type" => "string", "enum" => ["me"]},
                 %{"type" => "string", "format" => "uuid"}
               ]
             }
    end
  end

  # Catches: a struct's nil fields left optional in an answer, which always sends them, so a
  # generated client types them `T | null | undefined` and can't pass them on as `T | null`.
  test "a struct an action answers with lists every field, nullable or not", %{spec: spec} do
    stats =
      spec["paths"]["/posts/word-stats"]["get"]["responses"]["200"]["content"]["application/json"][
        "schema"
      ]

    assert stats["required"] == ["count", "longest", "repeated"]
    assert stats["properties"]["repeated"]["type"] == ["string", "null"]
  end

  # Catches: a defaulted or optional input marked required, or a path param repeated in the
  # body.
  test "a write's body lists the action's inputs", %{spec: spec} do
    create = spec["paths"]["/posts"]["post"]["requestBody"]["content"]["application/json"]

    assert Enum.sort(Map.keys(create["schema"]["properties"])) ==
             ["author_id", "published", "slug", "summary", "title"]

    assert Enum.sort(create["schema"]["required"]) == ["slug", "title"]

    touch = spec["paths"]["/posts/{id}/touch"]["post"]
    assert [%{"name" => "id", "in" => "path"}] = touch["parameters"]
    refute Map.has_key?(touch, "requestBody")
    assert Map.keys(touch["responses"]) |> Enum.sort() == ["204", "400", "403"]
  end

  # Catches: a generic action behind `get` documented with a body, or without its result.
  # Catches: a body with files documented as JSON, which a client would send its files in.
  test "a body with files is multipart, each file a binary string", %{spec: spec} do
    assert %{"multipart/form-data" => %{"schema" => schema}} =
             spec["paths"]["/posts/file-names"]["post"]["requestBody"]["content"]

    assert schema["properties"]["files"] == %{
             "type" => "array",
             "items" => %{"type" => "string", "format" => "binary"}
           }
  end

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
