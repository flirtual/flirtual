defmodule AshRest.RouterTest do
  use ExUnit.Case, async: false

  import Plug.Test

  alias Ash.DataLayer.Ets
  alias Ash.Error.Query.InvalidFilterValue
  alias AshRest.Test.{Author, Member, Post, Router}

  setup do
    on_exit(fn ->
      Ets.stop(Author)
      Ets.stop(Post)
      Ets.stop(Member)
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

  defp send_json(method, path, actor, body) do
    conn =
      conn(method, path, body && Jason.encode!(body))
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> Ash.PlugHelpers.set_actor(actor)
      |> Router.call([])

    {conn.status, if(conn.resp_body == "", do: nil, else: Jason.decode!(conn.resp_body))}
  end

  defp send_multipart(path, actor, parts) do
    body =
      Enum.map_join(parts, fn {name, filename, value} ->
        disposition =
          if filename,
            do: ~s(form-data; name="#{name}"; filename="#{filename}"),
            else: ~s(form-data; name="#{name}")

        "--boundary\r\ncontent-disposition: #{disposition}\r\n\r\n#{value}\r\n"
      end) <> "--boundary--\r\n"

    conn =
      conn(:post, path, body)
      |> Plug.Conn.put_req_header("content-type", "multipart/form-data; boundary=boundary")
      |> Ash.PlugHelpers.set_actor(actor)
      |> Router.call([])

    {conn.status, Jason.decode!(conn.resp_body)}
  end

  describe "writes" do
    test "a write sees the fields its actor may not read, and still leaves them out",
         %{ada: ada, bea: bea} do
      # Running the action on the record as the actor reads it, with its email forbidden.
      assert {200, %{"nickname" => "ada@example.com"} = body} =
               send_json(:patch, "/authors/#{ada.id}/nickname-from-email", bea, %{})

      refute Map.has_key?(body, "email")
    end

    # Catches: a route's `body` input still looked for under its own name, so the client
    # repeats the route in the body; or a body of another shape let through.
    test "a route's body is its one input, whole", %{ada: ada} do
      assert {{200, %{"nickname" => "vr,irl"}},
              {400, %{"errors" => [%{"code" => "invalid_body"}]}}} =
               {send_json(:put, "/authors/#{ada.id}/tags", ada, ["vr", "irl"]),
                send_json(:put, "/authors/#{ada.id}/tags", ada, %{tags: ["vr"]})}
    end

    # Catches: a write that names its answer still sending the whole record, or leaving out a
    # field it names.
    test "a write's answer is only the fields it names", %{ada: ada} do
      assert send_json(:put, "/authors/#{ada.id}/tags", ada, ["vr", "irl"]) ==
               {200, %{"nickname" => "vr,irl"}}
    end

    # Catches: a write that answers with a relationship sending the record that holds it, or
    # the relationship as it was before the write.
    test "a write's answer is the related records it names, as written",
         %{ada: ada, published: published, draft: draft} do
      assert {200, posts} =
               send_json(:patch, "/authors/#{ada.id}/posts", ada, %{
                 posts: [%{id: published.id, title: "Renamed"}]
               })

      assert posts |> Enum.map(&{&1["id"], &1["title"]}) |> Enum.sort() ==
               Enum.sort([{published.id, "Renamed"}, {draft.id, "Draft"}])
    end

    # Catches: the body ignored.
    # Catches: the hook skipped, given the rendered body instead of what the action returned,
    # or run for a write that failed, which would sign someone in on a refused request.
    test "a write's on_success sees what it returned, only when it succeeds", %{
      published: published
    } do
      for {path, body, expected} <- [
            {"/posts", %{title: "New", slug: "new"}, {201, ["new"], []}},
            {"/posts", %{title: ["not", "a", "title"]}, {400, [], []}},
            {"/posts/#{published.id}/touch", %{}, {204, [], ["nothing"]}}
          ] do
        conn =
          conn(:post, path, Jason.encode!(body))
          |> Plug.Conn.put_req_header("content-type", "application/json")
          |> Router.call([])

        assert {conn.status, Plug.Conn.get_resp_header(conn, "x-created"),
                Plug.Conn.get_resp_header(conn, "x-touched")} == expected
      end
    end

    # Catches: the answer rendered before the hook, for whoever made the request, so a sign-in
    # answers with what a visitor may see of the user it just signed in.
    test "a write's answer is loaded for the actor its on_success sets" do
      assert {200, %{"name" => "Ada", "is_actor" => true}} =
               send_json(:post, "/authors/sign-in", nil, %{name: "Ada"})
    end

    # Catches: a record in a union dumped as stored, which sends the fields its field policies
    # hide; or the union's other members no longer answering as their type stores them.
    test "a union answers as its member, a record with only the fields the actor may see" do
      assert {200, %{"name" => "Ada"} = ada} =
               send_json(:post, "/authors/find", nil, %{name: "Ada"})

      refute Map.has_key?(ada, "email")

      assert {200, %{"name" => "Cy"}} = send_json(:post, "/authors/find", nil, %{name: "Cy"})
    end

    # Catches: records in a typed map dumped as stored, which sends the fields their field
    # policies hide and leaves out what the resource loads; or a field without a value sent
    # as null, where it used to be left out.
    test "a typed map answers with its records as the resource renders them", %{ada: ada} do
      assert {200, %{"authors" => authors} = body, _} = get("/authors/directory", nil)

      assert {200, rendered, _} = get("/authors/#{ada.id}", nil)

      assert {Map.keys(body), Enum.find(authors, &(&1["id"] == ada.id)), rendered["email"]} ==
               {["authors"], rendered, nil}
    end

    # Catches: a write's `read_action` ignored for the primary read, or its path params matched
    # against attributes when they are that read's arguments, so `me` never names the actor.
    test "a write finds its record with its read_action's arguments" do
      me = Ash.create!(Member, %{name: "Me"})
      other = Ash.create!(Member, %{name: "Other"})

      assert {send_json(:patch, "/members/me", me, %{name: "Renamed"}),
              send_json(:patch, "/members/#{other.id}", me, %{name: "Changed"}),
              send_json(:delete, "/members/me", nil, nil)} ==
               {{200, %{"id" => me.id, "name" => "Renamed"}},
                {200, %{"id" => other.id, "name" => "Changed"}},
                {404,
                 %{
                   "errors" => [
                     %{"code" => "not_found", "fields" => []}
                   ]
                 }}}
    end

    # Catches: `put` not answering, or a `post` or `delete` that runs an update refused, run as
    # a create, or answered as if it destroyed the record.
    test "post adds, put sets and delete takes away, with updates" do
      me = Ash.create!(Member, %{name: "Me"})

      assert {send_json(:post, "/members/me/nicknames", me, %{nickname: "Too"}),
              send_json(:put, "/members/me/name", me, %{name: "Set"}),
              send_json(:delete, "/members/me/name", me, nil)} ==
               {{200, %{"id" => me.id, "name" => "Me Too"}},
                {200, %{"id" => me.id, "name" => "Set"}}, {200, %{"id" => me.id, "name" => nil}}}
    end

    test "a create takes its inputs from the body", %{ada: ada} do
      body = %{"title" => "New", "slug" => "new", "summary" => "Short", "author_id" => ada.id}

      assert {201, %{"id" => id, "title" => "New", "summary" => "Short"}} =
               send_json(:post, "/posts", ada, body)

      assert %Post{title: "New", summary: "Short"} = Ash.get!(Post, id, authorize?: false)
    end

    # Catches: an update that skips its policy, or runs on a record the actor can't see,
    # which would also reveal that the record exists; or a refusal without an actor answered
    # 403, when signing in might allow it.
    test "an update runs only for an actor allowed it, on a record they can read",
         %{ada: ada, bea: bea, published: published, draft: draft} do
      assert {403, %{"errors" => [%{"code" => "forbidden"}]}} =
               send_json(:patch, "/posts/#{published.id}", bea, %{"title" => "Mine"})

      assert {404, _} = send_json(:patch, "/posts/#{draft.id}", bea, %{"title" => "Mine"})

      assert {401, %{"errors" => [%{"code" => "unauthenticated"}]}} =
               send_json(:patch, "/posts/#{published.id}", nil, %{"title" => "Mine"})

      assert {200, %{"title" => "Renamed"}} =
               send_json(:patch, "/posts/#{published.id}", ada, %{"title" => "Renamed"})

      assert %Post{title: "Renamed"} = Ash.get!(Post, published.id, authorize?: false)
      assert %Post{title: "Draft"} = Ash.get!(Post, draft.id, authorize?: false)
    end

    # Catches: a refused actor answered with what was wrong with their input, which Ash works
    # out from the stored record before it authorizes the write.
    test "an update or destroy refuses an actor before it answers for their input",
         %{ada: ada, bea: bea, published: published} do
      assert {403, %{"errors" => [%{"code" => "forbidden"}]}} =
               send_json(:patch, "/posts/#{published.id}", bea, %{"title" => nil})

      assert {401, %{"errors" => [%{"code" => "unauthenticated"}]}} =
               send_json(:patch, "/posts/#{published.id}", nil, %{"title" => nil})

      assert {400, %{"errors" => [%{"code" => "title_required"}]}} =
               send_json(:patch, "/posts/#{published.id}", ada, %{"title" => nil})

      assert %Post{title: "Out"} = Ash.get!(Post, published.id, authorize?: false)
    end

    # Catches: a base route's `param` read as an attribute of its own name, so no record is
    # found, or ignored, so any record is.
    test "a base route's param names a record by its primary key",
         %{ada: ada, bea: bea, published: published, draft: draft} do
      assert {{200, %{"title" => "Draft"}, _}, {404, _, _}} =
               {get("/articles/#{draft.id}", ada), get("/articles/#{draft.id}", bea)}

      assert {200, %{"title" => "Renamed"}} =
               send_json(:patch, "/articles/#{published.id}", ada, %{"title" => "Renamed"})

      assert %Post{title: "Draft"} = Ash.get!(Post, draft.id, authorize?: false)
    end

    test "a destroy answers 204 and the record is gone", %{ada: ada, published: published} do
      assert {204, nil} = send_json(:delete, "/posts/#{published.id}", ada, nil)
      assert {:error, _} = Ash.get(Post, published.id, authorize?: false)
    end

    # Catches: a generic action's result dropped, one returning nothing sent as `null`, or a
    # body ignored behind a method other than post.
    test "a generic action answers with what it returns, or 204, behind any write method",
         %{ada: ada, published: published} do
      for {method, path, body, expected} <- [
            {:post, "/posts/word-count", %{"text" => "one two three"}, {200, 3}},
            {:post, "/posts/#{published.id}/touch", %{}, {204, nil}},
            {:patch, "/posts/#{published.id}/pin", %{}, {204, nil}},
            {:delete, "/posts/#{published.id}/purge", %{"reason" => "spam"}, {200, 4}}
          ] do
        assert send_json(method, path, ada, body) == expected, "#{method} #{path}"
      end
    end

    # Catches: Plug's reading, which keeps only the last part of an array sent as OpenAPI sends
    # it, or a one-item array, sent as a single part, refused as not a list.
    test "a multipart body takes each array item from a part of its own", %{ada: ada} do
      for {files, expected} <- [
            {["a.txt", "b.txt"], ["re-a.txt", "re-b.txt"]},
            {["a.txt"], ["re-a.txt"]}
          ] do
        parts = [{"prefix", nil, "re-"} | Enum.map(files, &{"files", &1, "contents of " <> &1})]
        assert send_multipart("/posts/file-names", ada, parts) == {200, expected}, inspect(files)
      end
    end

    # Catches: `max_body_length` ignored, so writes keep Plug's 8 MB default.
    test "a body over max_body_length is refused", %{ada: ada} do
      assert_raise Plug.Parsers.RequestTooLargeError, fn ->
        send_json(:post, "/posts/word-count", ada, %{"text" => String.duplicate("a ", 600)})
      end

      assert {200, 2} = send_json(:post, "/posts/word-count", ada, %{"text" => "a b"})
    end

    test "a body that isn't a JSON object is refused", %{ada: ada} do
      assert {400, %{"errors" => [%{"code" => "invalid_body"}]}} =
               send_json(:post, "/posts", ada, ["title"])
    end
  end

  describe "fields" do
    # Catches: a hidden field leaking its value, or sent as null, which names every private
    # field to whoever can't see it; or an empty field left out.
    test "a hidden field is left out, and an empty one is null", %{ada: ada, bea: bea} do
      assert {200, body, _} = get("/authors/#{bea.id}", ada)

      assert body == %{
               "id" => bea.id,
               "name" => "Bea",
               "nickname" => "B",
               "name_length" => 3,
               "is_actor" => false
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

    # Catches: domains matched in the order listed, so an earlier domain's `/posts/:id` reads
    # `featured` as an id.
    test "a fixed segment wins over a param in another domain", %{bea: bea} do
      conn =
        :get
        |> conn("/posts/featured")
        |> Ash.PlugHelpers.set_actor(bea)
        |> AshRest.Test.ShelfRouter.call([])

      assert {conn.status, Jason.decode!(conn.resp_body)["slug"]} == {200, "out"}
    end

    # Catches: a generic action behind `get` reading a body it doesn't have, or answering
    # without the `ETag` a read carries.
    test "a generic action behind get takes its inputs from the query", %{bea: bea} do
      assert {200, 2, conn} = get("/posts/word-count?text=one+two", bea)
      assert [_etag] = Plug.Conn.get_resp_header(conn, "etag")
      assert {400, _, _} = get("/posts/word-count", bea)
    end

    # Catches: a generic action's struct result handed to Jason as is, which has no encoder for it.
    test "a generic action answers with its typed struct as a JSON object", %{bea: bea} do
      assert {200, %{"count" => 3, "longest" => "three"}, _} =
               get("/posts/word-stats?text=one+three+two", bea)
    end

    # Catches: a struct's field without a value left out, where the OpenAPI document requires
    # every field of a struct an action answers with.
    test "a generic action's struct answers with every field, null when it has no value",
         %{bea: bea} do
      assert {200, %{"first" => "one", "last" => nil}, _} = get("/posts/word-ends?text=one", bea)
    end

    test "path params reach the action as arguments", %{bea: bea} do
      assert {200, %{"slug" => "out"}, _} = get("/posts/by-slug/out", bea)
      assert {404, _, _} = get("/posts/by-slug/draft", bea)
    end

    test "a query parameter given more than once reaches an array argument whole", %{ada: ada} do
      # Keeping only the last value, as Plug's own parsing of `?slugs=out&slugs=draft` does.
      assert {200, results, _} = get("/posts/by-slugs?slugs=out&slugs=draft", ada)
      assert results |> Enum.map(& &1["slug"]) |> Enum.sort() == ["draft", "out"]
      # Passing one value as a bare string, which the array argument refuses.
      assert {200, [%{"slug" => "out"}], _} = get("/posts/by-slugs?slugs=out", ada)
    end

    # Catches: a read whose filter needs the actor, asked without one, answered as an opaque
    # error rather than telling the client to sign in.
    test "a read whose filter needs an actor tells a visitor to sign in", %{ada: ada} do
      assert {401, %{"errors" => [%{"code" => "unauthenticated"}]}, _} = get("/posts/mine", nil)
      assert {200, [%{"title" => _} | _], _} = get("/posts/mine", ada)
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

    # Catches: a route's `cache_control` ignored, or its function called without the request's
    # query or input, or without its own arguments.
    test "a read answers with its route's Cache-Control, or else Plug's", %{ada: ada} do
      cache_control = fn path ->
        {200, _, conn} = get(path, ada)
        Plug.Conn.get_resp_header(conn, "cache-control")
      end

      assert cache_control.("/authors/#{ada.id}") == ["max-age=0, private, must-revalidate"]
      assert cache_control.("/authors") == ["public, max-age=60"]
      assert cache_control.("/posts/by-slugs?slugs=out&slugs=draft") == ["public, max-age=2"]
      assert cache_control.("/posts/word-count?text=a+b+c") == ["public, max-age=3, immutable"]
    end
  end

  describe "errors" do
    test "an error without a ToRestError implementation keeps its message to the logs",
         %{ada: ada} do
      log =
        ExUnit.CaptureLog.capture_log(fn ->
          assert {400, %{"errors" => [error]}, _} = get("/posts/broken", ada)
          assert %{"code" => "invalid", "fields" => [], "id" => id} = error
          refute Map.has_key?(error, "message")
          send(self(), {:id, id})
        end)

      assert_received {:id, id}
      assert log =~ id
      assert log =~ "db.internal:5432"
    end

    test "an argument error names the field, not the value sent", %{ada: ada} do
      assert {400, %{"errors" => [error]}, _} = get("/posts/by-slug/secret-value", ada)

      assert error == %{
               "code" => "slug_invalid",
               "fields" => ["slug"]
             }
    end

    test "a bad filter value answers without the query the data layer attached" do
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
                      fields: []
                    }
                  ]
                }}
    end
  end

  describe "telemetry" do
    test "names the matched route by its template under the mount path", %{ada: ada, draft: draft} do
      test_pid = self()
      handler = "router-matched-#{inspect(test_pid)}"

      :telemetry.attach(
        handler,
        [:ash_rest, :router, :matched],
        fn _event, _measurements, metadata, _ -> send(test_pid, {:matched, metadata}) end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler) end)

      conn = %{
        conn(:get, "/api/rest/posts/by-slug/draft")
        | script_name: ["api", "rest"],
          path_info: ["posts", "by-slug", "draft"]
      }

      conn |> Ash.PlugHelpers.set_actor(ada) |> Router.call([])

      assert_received {:matched,
                       %{route: "/api/rest/posts/by-slug/:slug", resource: Post, action: :by_slug}}

      get("/posts/#{draft.id}", ada)
      assert_received {:matched, %{route: "/posts/:id", action: :read}}

      get("/nowhere", ada)
      refute_received {:matched, _}
    end
  end
end
