defmodule AshRest.RouterTest do
  use ExUnit.Case, async: false

  import Plug.Test

  alias Ash.DataLayer.Ets
  alias Ash.Error.Query.InvalidFilterValue
  alias AshRest.Test.{Author, Post, Router}

  setup do
    on_exit(fn ->
      Ets.stop(Author)
      Ets.stop(Post)
    end)

    ada = Ash.create!(Author, %{name: "Ada", email: "ada@example.com"})
    bea = Ash.create!(Author, %{name: "Bea", email: "bea@example.com", nickname: "B"})

    published =
      Ash.create!(Post, %{title: "Out", slug: "out", published: true, author_id: ada.id})

    draft = Ash.create!(Post, %{title: "Draft", slug: "draft", author_id: ada.id})

    %{ada: ada, bea: bea, published: published, draft: draft}
  end

  defp get(path, actor, headers \\ []) do
    conn =
      Enum.reduce(headers, conn(:get, path), fn {key, value}, conn ->
        Plug.Conn.put_req_header(conn, key, value)
      end)

    conn = conn |> Ash.PlugHelpers.set_actor(actor) |> Router.call([])
    body = if conn.resp_body == "", do: nil, else: Jason.decode!(conn.resp_body)
    {conn.status, body, conn}
  end

  describe "fields" do
    test "a hidden field is absent, an empty one is null", %{ada: ada, bea: bea} do
      assert {200, body, _} = get("/authors/#{bea.id}", ada)

      assert body == %{
               "id" => bea.id,
               "name" => "Bea",
               "nickname" => "B",
               "name_length" => 3
             }

      assert {200, own, _} = get("/authors/#{ada.id}", ada)
      assert own["email"] == "ada@example.com"
      assert Map.fetch(own, "nickname") == {:ok, nil}
    end
  end

  describe "reads" do
    test "a record the actor may not read is a 404, as is one that doesn't exist",
         %{ada: ada, bea: bea, draft: draft} do
      assert {200, %{"title" => "Draft"}, _} = get("/posts/#{draft.id}", ada)
      assert {404, %{"errors" => [%{"code" => "not_found"}]}, _} = get("/posts/#{draft.id}", bea)
      assert {404, _, _} = get("/posts/#{Ash.UUID.generate()}", bea)
    end

    test "a fixed segment wins over a param, whatever the declaration order", %{bea: bea} do
      assert {200, %{"slug" => "out"}, _} = get("/posts/featured", bea)
    end

    test "path params reach the action as arguments", %{bea: bea} do
      assert {200, %{"slug" => "out"}, _} = get("/posts/by-slug/out", bea)
      assert {404, _, _} = get("/posts/by-slug/draft", bea)
    end

    test "an index holds only what the actor may read", %{ada: ada, bea: bea} do
      assert {200, %{"results" => results, "has_more" => false}, _} = get("/posts", bea)
      assert Enum.map(results, & &1["title"]) == ["Out"]

      assert {200, %{"results" => [_], "has_more" => true}, _} = get("/posts?limit=1", ada)
      assert {400, %{"errors" => [%{"code" => "invalid_page"}]}, _} = get("/posts?limit=-1", ada)
    end
  end

  describe "includes" do
    test "a relationship is sent only when included, filtered by its read policy",
         %{ada: ada, bea: bea} do
      assert {200, plain, _} = get("/authors/#{ada.id}", bea)
      refute Map.has_key?(plain, "posts")

      assert {200, %{"posts" => posts}, _} = get("/authors/#{ada.id}?include=posts", bea)
      assert Enum.map(posts, & &1["title"]) == ["Out"]

      assert {200, %{"posts" => own}, _} = get("/authors/#{ada.id}?include=posts", ada)
      assert own |> Enum.map(& &1["title"]) |> Enum.sort() == ["Draft", "Out"]
    end

    test "only offered paths may be included", %{ada: ada, published: published} do
      assert {200, %{"author" => %{"name" => "Ada"}}, _} =
               get("/posts/#{published.id}?include=author", ada)

      assert {400, %{"errors" => [%{"code" => "invalid_include", "fields" => ["include"]}]}, _} =
               get("/posts/#{published.id}?include=author.posts", ada)
    end
  end

  describe "caching" do
    test "a matching If-None-Match gets a bodyless 304", %{ada: ada, bea: bea} do
      assert {200, _, conn} = get("/authors/#{bea.id}", ada)
      [etag] = Plug.Conn.get_resp_header(conn, "etag")

      assert {304, nil, _} = get("/authors/#{bea.id}", ada, [{"if-none-match", etag}])

      # What the actor sees is part of the answer, so another actor's copy doesn't match.
      assert {200, _, _} = get("/authors/#{bea.id}", bea, [{"if-none-match", etag}])
    end
  end

  describe "errors" do
    test "an error without a ToRestError implementation keeps its message to the logs",
         %{ada: ada} do
      log =
        ExUnit.CaptureLog.capture_log(fn ->
          assert {400, %{"errors" => [error]}, _} = get("/posts/broken", ada)
          assert %{"code" => "invalid", "fields" => [], "id" => id} = error
          assert error["message"] == "Invalid request (error #{id})"
          send(self(), {:id, id})
        end)

      assert_received {:id, id}
      assert log =~ id
      assert log =~ "db.internal:5432"
    end

    test "an argument error names the field and rule, not the value sent", %{ada: ada} do
      assert {400, %{"errors" => [error]}, _} = get("/posts/by-slug/secret-value", ada)

      assert error == %{
               "code" => "invalid_argument",
               "message" => "Invalid value for slug: length must be less than or equal to 8",
               "fields" => ["slug"]
             }
    end

    test "a bad filter value names the value, not the query the data layer attached" do
      error =
        InvalidFilterValue.exception(
          value: "not-a-uuid",
          context: %{query: "select * from posts where secret_column = $1"}
        )

      assert AshRest.Error.response(error) ==
               {400,
                %{
                  errors: [
                    %{
                      code: "invalid_filter_value",
                      message: ~s(Invalid value "not-a-uuid"),
                      fields: []
                    }
                  ]
                }}
    end
  end
end
