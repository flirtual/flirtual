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
end
