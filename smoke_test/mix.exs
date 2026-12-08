defmodule SmokeTest.MixProject do
  use Mix.Project

  # SYSTEM_PATH points to the checkout of the Nerves system to test.
  @system_path System.get_env("SYSTEM_PATH") || raise("SYSTEM_PATH is not set")
  @system @system_path
          |> Path.join("mix.exs")
          |> File.read!()
          |> then(&Regex.run(~r/@app :(\w+)/, &1))
          |> List.last()
          |> String.to_atom()

  def project do
    [
      app: :smoke_test,
      version: "0.1.0",
      elixir: "~> 1.17",
      archives: [nerves_bootstrap: "~> 1.13"],
      deps: deps(),
      releases: [
        smoke_test: [
          overwrite: true,
          cookie: "smoke_test",
          include_erts: &Nerves.Release.erts/0,
          steps: [&Nerves.Release.init/1, :assemble],
          strip_beams: true
        ]
      ]
    ]
  end

  def application do
    [mod: {SmokeTest, []}, extra_applications: [:logger]]
  end

  defp deps do
    [
      {:nerves, "~> 1.15", runtime: false},
      {:shoehorn, "~> 0.9"},
      {:nerves_runtime, "~> 0.13"},
      {:muontrap, "~> 1.5"},
      {@system, path: @system_path, runtime: false, nerves: [compile: true]}
    ]
  end
end
