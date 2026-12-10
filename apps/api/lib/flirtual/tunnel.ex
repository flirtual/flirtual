defmodule Flirtual.Tunnel do
  use GenServer, shutdown: 8_000

  require Logger

  @grace_period 3
  @kill_after @grace_period + 2
  @restart_delay 5_000
  @max_restart_delay 300_000
  @stable_after 60_000
  @metrics "127.0.0.1:20241"

  @wrapper ~S"""
  kill_after=$1
  shift
  exec 3<&0
  "$@" &
  pid=$!
  (
    read -r _ <&3
    kill -TERM "$pid" || exit
    while [ "$kill_after" -gt 0 ] && kill -0 "$pid"; do
      sleep 1
      kill_after=$((kill_after - 1))
    done
    kill -0 "$pid" && kill -KILL "$pid"
  ) >/dev/null 2>&1 &
  wait "$pid"
  """

  def start_link(options), do: GenServer.start_link(__MODULE__, options, name: __MODULE__)

  def ready? do
    if Application.get_env(:flirtual, __MODULE__)[:token] do
      match?(
        {:ok, %{status: 200}},
        Req.get("http://#{@metrics}/ready", retry: false, receive_timeout: 1_000)
      )
    else
      true
    end
  end

  @impl true
  def init(_options) do
    case System.find_executable("cloudflared") do
      nil ->
        Logger.error("TUNNEL_TOKEN is set but cloudflared isn't installed")
        :ignore

      executable ->
        Process.flag(:trap_exit, true)
        {:ok, start(%{executable: executable, port: nil, started_at: nil, delay: @restart_delay})}
    end
  end

  @impl true
  def handle_info({port, {:data, {_, line}}}, %{port: port} = state) do
    log(line)
    {:noreply, state}
  end

  def handle_info({port, {:exit_status, status}}, %{port: port} = state) do
    delay =
      if System.monotonic_time(:millisecond) - state.started_at >= @stable_after,
        do: @restart_delay,
        else: state.delay

    Logger.warning("cloudflared exited with status #{status}, restarting in #{div(delay, 1000)}s")
    {:noreply, schedule_restart(%{state | port: nil}, delay)}
  end

  def handle_info(:restart, state), do: {:noreply, start(state)}

  def handle_info(_message, state), do: {:noreply, state}

  @impl true
  def terminate(_reason, %{port: nil}), do: :ok

  def terminate(_reason, %{port: port}) do
    Port.command(port, "\n")
    drain(port, System.monotonic_time(:millisecond) + (@kill_after + 1) * 1000)
  rescue
    ArgumentError -> :ok
  end

  defp drain(port, deadline) do
    receive do
      {^port, {:data, {_, line}}} ->
        log(line)
        drain(port, deadline)

      {^port, {:exit_status, _}} ->
        :ok
    after
      max(deadline - System.monotonic_time(:millisecond), 0) -> :ok
    end
  end

  defp start(state) do
    port =
      Port.open({:spawn_executable, "/bin/sh"}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        line: 4096,
        args:
          ["-c", @wrapper, "cloudflared", to_string(@kill_after), state.executable] ++
            ~w(tunnel --no-autoupdate --post-quantum --grace-period #{@grace_period}s --metrics #{@metrics} run)
      ])

    %{state | port: port, started_at: System.monotonic_time(:millisecond)}
  rescue
    error ->
      Logger.warning("couldn't start cloudflared: #{Exception.message(error)}")
      schedule_restart(state, state.delay)
  end

  defp schedule_restart(state, delay) do
    Process.send_after(self(), :restart, delay)
    %{state | delay: min(delay * 2, @max_restart_delay)}
  end

  defp log(line) do
    case String.split(line, " ", parts: 3) do
      [_time, "DBG", message] ->
        Logger.debug("cloudflared: " <> message)

      [_time, "INF", message] ->
        Logger.info("cloudflared: " <> message)

      [_time, level, message] when level in ~w(WRN ERR FTL) ->
        Logger.warning("cloudflared: " <> message)

      _ ->
        Logger.info("cloudflared: " <> line)
    end
  end
end
