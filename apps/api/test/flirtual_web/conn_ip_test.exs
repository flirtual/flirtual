defmodule FlirtualWeb.ConnIpTest do
  use ExUnit.Case, async: false

  import Plug.Test

  alias FlirtualWeb.{ClientIp, Utilities}

  @tunnel {0, 0, 0, 0, 0, 0xFFFF, 0x7F00, 1}
  @fly_proxy {0, 0, 0, 0, 0, 0xFFFF, 0xAC10, 0x000A}
  @public {198, 51, 100, 9}
  @private ~w(127.0.0.0/8 ::1 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 fc00::/7)

  setup do
    saved = Application.get_env(:flirtual, ClientIp)
    on_exit(fn -> Application.put_env(:flirtual, ClientIp, saved) end)
  end

  defp configure(header, proxies \\ @private),
    do: Application.put_env(:flirtual, ClientIp, header: header, proxies: proxies)

  defp request(remote_ip, headers) do
    conn = %{conn(:get, "/v1/health") | remote_ip: remote_ip}

    headers
    |> Enum.reduce(conn, fn {key, value}, conn -> Plug.Conn.put_req_header(conn, key, value) end)
    |> ClientIp.call([])
  end

  defp ip(remote_ip, headers), do: request(remote_ip, headers) |> Utilities.get_conn_ip()

  defp region(remote_ip, headers), do: request(remote_ip, headers) |> Utilities.get_conn_region()

  describe "cf-connecting-ip from private peers (the default)" do
    setup do: configure("cf-connecting-ip")

    test "trusts the tunnel and Fly's proxy" do
      assert ip(@tunnel, [{"cf-connecting-ip", "203.0.113.7"}]) == "203.0.113.7"
      assert ip({0, 0, 0, 0, 0, 0, 0, 1}, [{"cf-connecting-ip", "203.0.113.7"}]) == "203.0.113.7"
      assert ip(@fly_proxy, [{"cf-connecting-ip", "2001:db8::7"}]) == "2001:db8::7"
    end

    test "ignores the header from a public peer" do
      assert ip(@public, [{"cf-connecting-ip", "192.0.2.8"}]) == "198.51.100.9"
    end

    test "falls back to the peer without the header" do
      assert ip(@tunnel, []) == "::ffff:127.0.0.1"
      assert ip(@fly_proxy, [{"fly-client-ip", "192.0.2.8"}]) == "::ffff:172.16.0.10"
    end

    test "reads region only from a trusted peer" do
      headers = [
        {"cf-connecting-ip", "203.0.113.7"},
        {"cf-region", "Ontario"},
        {"cf-ipcountry", "CA"}
      ]

      assert region(@fly_proxy, headers) == "Ontario, CA"
      assert region(@public, headers) == nil
    end
  end

  describe "cf-connecting-ip from the tunnel only" do
    setup do: configure("cf-connecting-ip", ~w(127.0.0.0/8 ::1))

    test "trusts the tunnel" do
      assert ip(@tunnel, [{"cf-connecting-ip", "203.0.113.7"}, {"fly-client-ip", "192.0.2.4"}]) ==
               "203.0.113.7"
    end

    test "ignores the header through Fly's proxy" do
      assert ip(@fly_proxy, [{"cf-connecting-ip", "192.0.2.8"}]) == "::ffff:172.16.0.10"
      assert region(@fly_proxy, [{"cf-ipcountry", "CA"}]) == nil
    end
  end

  describe "fly-client-ip" do
    setup do: configure("fly-client-ip")

    test "trusts Fly's proxy, and ignores Cloudflare's headers" do
      headers = [
        {"fly-client-ip", "203.0.113.7"},
        {"cf-connecting-ip", "192.0.2.8"},
        {"cf-ipcountry", "CA"}
      ]

      assert ip(@fly_proxy, headers) == "203.0.113.7"
      assert region(@fly_proxy, headers) == nil
    end
  end

  describe "x-forwarded-for" do
    setup do: configure("x-forwarded-for", ~w(203.0.113.0/24))

    test "takes the last address before the trusted proxies" do
      assert ip({203, 0, 113, 2}, [{"x-forwarded-for", "192.0.2.8, 198.51.100.20, 203.0.113.5"}]) ==
               "198.51.100.20"
    end

    test "ignores the header from an untrusted peer" do
      assert ip(@public, [{"x-forwarded-for", "192.0.2.8"}]) == "198.51.100.9"
    end
  end

  describe "no header" do
    setup do: configure(nil)

    test "uses the peer" do
      assert ip(@tunnel, [{"cf-connecting-ip", "192.0.2.8"}]) == "::ffff:127.0.0.1"
      assert region(@tunnel, [{"cf-ipcountry", "CA"}]) == nil
    end
  end
end
