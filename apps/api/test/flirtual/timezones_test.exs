defmodule Flirtual.TimezonesTest do
  use ExUnit.Case, async: true

  alias Flirtual.Timezones

  for {retired, current} <- [
        {"CST6CDT", "America/Chicago"},
        {"EST5EDT", "America/New_York"},
        {"MST7MDT", "America/Denver"},
        {"PST8PDT", "America/Los_Angeles"}
      ] do
    test "resolves #{retired} to a zone every browser knows" do
      assert Timezones.resolve(unquote(retired)) == unquote(current)
    end
  end
end
