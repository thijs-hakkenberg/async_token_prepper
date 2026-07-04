defmodule AsyncTokenPrepper.Application do
  @moduledoc """
  Top-level supervision tree.

  Fault-isolation boundaries:

    * `Config.Store` and `Telemetry` are always-on singletons.
    * The LLM subtree is a single shared resource (one local Ollama / GPU),
      rate-limited and health-gated, isolated from repo work.
    * Each configured repo gets its own `:rest_for_one` subtree so a crash in
      one repo's worktree/watcher/coordinator never affects another repo.

  Later phases populate the LLM, per-repo, and MCP subtrees; Phase 0 boots the
  always-on singletons and the empty dynamic supervisor + registry.
  """

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      AsyncTokenPrepper.Config.Store,
      AsyncTokenPrepper.Telemetry,
      {Finch, name: AsyncTokenPrepper.Finch},
      AsyncTokenPrepper.LLM.HealthGate,
      {Registry, keys: :unique, name: AsyncTokenPrepper.Repo.Registry},
      {DynamicSupervisor, strategy: :one_for_one, name: AsyncTokenPrepper.Repo.DynamicSup},
      {Task.Supervisor, name: AsyncTokenPrepper.Job.TaskSupervisor}
    ]

    opts = [strategy: :one_for_one, name: AsyncTokenPrepper.Supervisor]
    Supervisor.start_link(children, opts)
  end
end
