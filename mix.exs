defmodule AsyncTokenPrepper.MixProject do
  use Mix.Project

  def project do
    [
      app: :async_token_prepper,
      version: "0.1.0",
      elixir: "~> 1.20",
      start_permanent: Mix.env() == :prod,
      elixirc_paths: elixirc_paths(Mix.env()),
      deps: deps(),
      test_paths: ["test", "features"]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger],
      mod: {AsyncTokenPrepper.Application, []}
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:req, "~> 0.5"},
      {:jason, "~> 1.4"},
      {:file_system, "~> 1.0"},
      {:ecto, "~> 3.12"},
      {:rustler, "~> 0.38"},
      {:telemetry, "~> 1.2"},
      {:telemetry_poller, "~> 1.1"},
      {:mox, "~> 1.1", only: :test},
      {:bypass, "~> 2.1", only: :test},
      {:cabbage, "~> 0.4", only: :test}
    ]
  end
end
