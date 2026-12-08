defmodule Flirtual.VRChatSessionTest do
  use ExUnit.Case, async: false

  alias Flirtual.VRChatSession

  # Catches invalidating the session (on a 401 from VRChat) crashing the process that holds it,
  # rather than dropping the connection so the next call signs in again.
  test "invalidating the session keeps the session process running" do
    pid = start_supervised!(VRChatSession)
    :sys.replace_state(pid, &%{&1 | connection: :signed_in})

    assert {VRChatSession.invalidate_session(), :sys.get_state(pid).connection} == {:ok, nil}
    assert Process.alive?(pid)
  end
end
