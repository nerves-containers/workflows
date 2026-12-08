defmodule SmokeTest do
  @moduledoc """
  Checks a booted system and prints the result to the console for `run.py`.
  """
  use Application

  @impl true
  def start(_type, _args) do
    children = [{Task, &run/0}]
    Supervisor.start_link(children, strategy: :one_for_one)
  end

  defp run do
    checks = [
      {"data partition", &data_partition/0},
      {"cgroups", &cgroups/0},
      {"container engine", &engine/0},
      {"container", &container/0}
    ]

    failed =
      Enum.find(checks, fn {name, check} ->
        result =
          try do
            check.()
          rescue
            e -> {:error, Exception.message(e)}
          end

        report("#{name}: #{inspect(result, printable_limit: 4000)}")
        result != :ok
      end)

    if failed, do: dump_logs()
    report(if failed, do: "FAILED", else: "PASSED")
  end

  # run.py passes this option for boards that boot from a RAM disk.
  defp data_partition do
    if File.read!("/proc/cmdline") =~ "smoke_test.tmpfs" do
      {_, 0} = System.cmd("mount", ~w(-t tmpfs tmpfs /root))
      :ok
    else
      check_data_partition("/root/smoke_test")
    end
  end

  defp check_data_partition(path) do
    with {:ok, mounts} <- File.read("/proc/mounts"),
         true <- mounts =~ ~r{ /root (ext4|f2fs) rw} || {:error, mounts},
         :ok <- File.write(path, "ok"),
         {:ok, "ok"} <- File.read(path),
         do: :ok
  end

  defp cgroups do
    missing = Enum.reject(~w(cpu memory devices), &File.exists?("/sys/fs/cgroup/#{&1}/tasks"))
    if missing == [], do: :ok, else: {:error, missing}
  end

  # Uses the same arguments as NervesContainers.BalenaEngine.
  defp engine do
    File.mkdir_p!("/data/etc/balena-engine")
    log = File.stream!("/tmp/engine.log")

    {:ok, _} =
      Task.start(fn ->
        MuonTrap.cmd("balena-engine-daemon", ~w(--data-root /root/balena --experimental),
          into: log,
          stderr_to_stdout: true
        )
      end)

    wait_for_engine(60)
  end

  defp wait_for_engine(attempts) do
    case balena(~w(version)) do
      {_, 0} -> :ok
      {output, _} when attempts == 0 -> {:error, output}
      _ -> Process.sleep(5000) && wait_for_engine(attempts - 1)
    end
  end

  # Publishing a port requires the bridge network, iptables NAT and cgroups.
  defp container do
    with {_, 0} <- balena(~w(import /usr/share/smoke_test/rootfs.tar.gz smoke)),
         {output, 0} <-
           balena(
             ~w(run --rm --memory 32m -p 8080:80 smoke /bin/sh -c) ++
               ["ip route | grep default && echo container-ok"]
           ),
         true <- output =~ "container-ok" do
      :ok
    else
      error -> {:error, error}
    end
  end

  defp balena(args), do: System.cmd("balena-engine", args, stderr_to_stdout: true)

  defp dump_logs do
    for {cmd, args} <- [{"tail", ~w(-n 60 /tmp/engine.log)}, {"dmesg", []}] do
      {output, _} = System.cmd(cmd, args, stderr_to_stdout: true)
      output |> String.split("\n") |> Enum.take(-60) |> Enum.each(&report/1)
    end
  end

  # IEx runs on HDMI on some systems, but the kernel console is always serial.
  defp report(line), do: File.write!("/dev/console", "SMOKE_TEST #{line}\r\n")
end
