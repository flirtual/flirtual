defmodule AshRest.SerializerTest do
  use ExUnit.Case, async: true

  alias AshRest.Serializer
  alias AshRest.Test.Author

  test "a record inside a map value is rendered, as a typed map calculation returns one" do
    id = Ash.UUID.generate()
    author = %Author{id: id, name: "Ada", email: "ada@example.com", nickname: nil, name_length: 3}

    # Passing the map through as it is, which leaves Jason a struct it can't encode.
    assert Serializer.render(%{author | name_length: [%{author: author, note: "x"}]}, []) == %{
             id: id,
             name: "Ada",
             email: "ada@example.com",
             nickname: nil,
             name_length: [
               %{
                 author: %{
                   id: id,
                   name: "Ada",
                   email: "ada@example.com",
                   nickname: nil,
                   name_length: 3
                 },
                 note: "x"
               }
             ]
           }
  end
end
