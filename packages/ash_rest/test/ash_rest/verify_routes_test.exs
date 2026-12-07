defmodule AshRest.VerifyRoutesTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  # A domain over the blog's resources with one route, and the warning its verifier gives.
  defp verify(route) do
    name = :"Elixir.AshRest.Test.Verify#{System.unique_integer([:positive])}"

    capture_io(:stderr, fn ->
      Code.compile_string("""
      defmodule #{inspect(name)} do
        use Ash.Domain, validate_config_inclusion?: false, extensions: [AshRest.Domain]

        rest do
          routes do
            base_route "/posts", AshRest.Test.Post do
              #{route}
            end
          end
        end

        resources do
          resource AshRest.Test.Post
        end
      end
      """)
    end)
  end

  # Catches: an include no request may ask for loaded anyway, one naming no relationship
  # failing only at request time, or one on a route that renders no records ignored silently.
  test "a route's include must lie inside the resource's includes, on a route with records" do
    for {route, message} <- [
          {"get :read, include: [:editor]", "editor is not in the `includes`"},
          {"get :read, include: [author: [:posts]]", "author.posts is not in the `includes`"},
          {"delete :destroy, include: [:author]", "answers with no AshRest.Test.Post"}
        ] do
      assert verify(route) =~ message, route
    end

    assert verify("get :read, include: [:author]") == ""
  end

  # Catches: an answer naming nothing on the resource, which every request would then fail.
  test "a route's answer must be fields or a relationship of its resource" do
    assert verify("patch :update, answer: :nope") =~
             "nope is not a relationship of AshRest.Test.Post"

    assert verify("patch :update, answer: [:title, :nope]") =~
             "nope is not a field of AshRest.Test.Post"

    assert verify("patch :update, answer: :author") == ""
    assert verify("patch :update, answer: [:title]") == ""
  end

  # Catches: a `body` naming nothing the action takes, which every request would then fail.
  test "a route's body must be an input of its action" do
    assert verify("patch :update, body: :nope") =~ "nope is not an input of :update"
    assert verify("patch :update, body: :title") == ""
  end

  # Catches: a read_action that isn't a read failing only at request time, or a path param
  # checked against the primary read when the route finds its record with another.
  test "a write's path params may be arguments of its read_action, which must be a read" do
    for {route, message} <- [
          {~s(patch :update, read_action: :word_count), ":word_count is not a read action"},
          {~s(patch :update, route: "/:slugs"), "`:slugs` in /posts/:slugs is neither"}
        ] do
      assert verify(route) =~ message, route
    end

    assert verify(~s(patch :update, route: "/:slugs", read_action: :by_slugs)) == ""
  end

  # Catches: a post or delete that adds or takes away with an update warned about, or a put
  # that runs a create let through.
  test "post, put and delete run updates, and put no creates" do
    assert {verify(~s(post :update, route: "/:id/x")), verify(~s(put :update, route: "/:id/x")),
            verify(~s(delete :update, route: "/:id/x")),
            verify(~s(put :create, route: "/:id/x")) =~ "is not a public update or action"} ==
             {"", "", "", true}
  end
end
