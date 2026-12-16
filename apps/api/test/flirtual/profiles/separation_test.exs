defmodule Flirtual.Profiles.SeparationTest do
  use ExUnit.Case, async: true

  alias Flirtual.Profiles.Separation

  @new_york %{longitude: -74.006, latitude: 40.7128, country: "us"}
  @philadelphia %{longitude: -75.1652, latitude: 39.9526, country: "us"}

  # Catches: distance told in the wrong units for where the viewer lives, rounded into the wrong
  # bucket, or made up when either location is missing.
  test "distance is in the viewer's units, rounded to a bucket" do
    assert [
             Separation.distance(@new_york, @philadelphia),
             Separation.distance(%{@new_york | country: "ca"}, @philadelphia),
             Separation.distance(%{@new_york | latitude: nil}, @philadelphia),
             Separation.distance(@new_york, %{@philadelphia | longitude: nil})
           ] == ["~100mi", "<100km", nil, nil]
  end

  # Catches: the offset given from the wrong side, so a match ahead of you reads as behind.
  test "time difference is how far ahead the other's timezone is" do
    kolkata = %{timezone: "Asia/Kolkata"}
    tokyo = %{timezone: "Asia/Tokyo"}

    assert [
             Separation.time_difference(kolkata, tokyo),
             Separation.time_difference(tokyo, kolkata),
             Separation.time_difference(kolkata, %{timezone: nil})
           ] == [12_600, -12_600, nil]
  end
end
