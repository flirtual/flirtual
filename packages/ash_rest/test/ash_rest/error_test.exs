defmodule AshRest.ErrorTest do
  use ExUnit.Case, async: true

  alias AshRest.Test.SlotTaken

  # Catches: a derived error sent with the bread crumbs Splode puts in front of its message,
  # which name our resources and actions, or with its status, code or fields lost.
  test "a derived error answers as declared, in its own words alone" do
    error = SlotTaken.exception(bread_crumbs: ["Error returned from: AshRest.Test.Post.create"])

    assert AshRest.Error.to_rest_errors(error) == [
             %AshRest.Error{
               status: 409,
               code: "slot_taken",
               message: "That slot is taken",
               fields: [:starts_at]
             }
           ]
  end
end
