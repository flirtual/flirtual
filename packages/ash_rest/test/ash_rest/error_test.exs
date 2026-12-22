defmodule AshRest.ErrorTest do
  use ExUnit.Case, async: true

  alias AshRest.Test.SlotTaken

  # Catches: a derived error's status, code or fields lost.
  test "a derived error answers as declared" do
    error = SlotTaken.exception([])

    assert AshRest.Error.to_rest_errors(error) == [
             %AshRest.Error{
               status: 409,
               code: "slot_taken",
               fields: [:starts_at]
             }
           ]
  end

  # Catches: a relationship error left unmapped, so it answers as an unexplained error.
  test "a relationship error names the relationship" do
    error =
      Ash.Error.Changes.InvalidRelationship.exception(relationship: :author)

    assert AshRest.Error.to_rest_errors(error) == [
             %AshRest.Error{
               status: 400,
               code: "invalid_relationship",
               fields: [:author]
             }
           ]
  end
end
