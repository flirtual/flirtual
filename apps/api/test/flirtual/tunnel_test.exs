defmodule Flirtual.TunnelTest do
  use ExUnit.Case, async: false

  alias Flirtual.Tunnel

  setup do
    saved = Application.get_env(:flirtual, Tunnel)
    on_exit(fn -> Application.put_env(:flirtual, Tunnel, saved) end)
  end

  test "ready without a tunnel" do
    Application.put_env(:flirtual, Tunnel, token: nil)
    assert Tunnel.ready?()
  end

  test "not ready when cloudflared isn't answering" do
    Application.put_env(:flirtual, Tunnel, token: "token")
    refute Tunnel.ready?()
  end
end
