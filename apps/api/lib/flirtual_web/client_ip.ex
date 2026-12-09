defmodule FlirtualWeb.ClientIp do
  @behaviour Plug

  import Plug.Conn

  @impl true
  def init(options), do: options

  @impl true
  def call(conn, _options) do
    config = Application.get_env(:flirtual, __MODULE__, [])
    header = config[:header]
    proxies = config[:proxies] || []

    if header && trusted?(conn.remote_ip, proxies) do
      ip = RemoteIp.from(conn.req_headers, headers: [header], proxies: proxies)

      conn
      |> put_private(:client_ip_header, header)
      |> Map.put(:remote_ip, ip || conn.remote_ip)
    else
      conn
    end
  end

  def cloudflare?(conn), do: conn.private[:client_ip_header] == "cf-connecting-ip"

  defp trusted?(ip, proxies) do
    ip = unmap(ip)

    Enum.any?(proxies, fn cidr ->
      {address, bits} = parse(cidr)

      tuple_size(address) == tuple_size(ip) and
        prefix(address, bits) == prefix(ip, bits)
    end)
  end

  defp unmap({0, 0, 0, 0, 0, 0xFFFF, high, low}),
    do: {div(high, 256), rem(high, 256), div(low, 256), rem(low, 256)}

  defp unmap(ip), do: ip

  defp parse(cidr) do
    [address | bits] = String.split(cidr, "/")
    {:ok, address} = :inet.parse_address(String.to_charlist(address))

    case bits do
      [] -> {address, if(tuple_size(address) == 4, do: 32, else: 128)}
      [bits] -> {address, String.to_integer(bits)}
    end
  end

  defp prefix(address, bits) do
    size = if tuple_size(address) == 4, do: 8, else: 16

    <<prefix::bitstring-size(^bits), _::bitstring>> =
      for part <- Tuple.to_list(address), into: <<>>, do: <<part::size(size)>>

    prefix
  end
end
