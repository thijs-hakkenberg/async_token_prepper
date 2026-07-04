defmodule Mix.Tasks.Atp.Gen do
  @moduledoc """
  Run a single compaction generation for a configured repo (one-shot).

      mix atp.gen --repo <repo_id>

  Bootstraps the read-view worktree if needed, runs a generation from the
  current source ref, and prints the outcome and manifest summary. Useful for
  a manual re-index or a cron-driven refresh outside the file-watcher.
  """
  @shortdoc "Run one compaction generation for a configured repo"

  use Mix.Task

  alias AsyncTokenPrepper.Config.Store
  alias AsyncTokenPrepper.Repo.{WorktreeManager, JobCoordinator}

  @impl true
  def run(argv) do
    {opts, _, _} = OptionParser.parse(argv, strict: [repo: :string])
    Mix.Task.run("app.start")

    id = opts[:repo] || Mix.raise("provide --repo <id>")
    repo = Store.repo(id) || Mix.raise("unknown repo id: #{id}")

    {:ok, _} = ensure_started({WorktreeManager, repo})
    {:ok, _} = ensure_started({JobCoordinator, repo})

    case JobCoordinator.run_now(repo.id) do
      {:ok, outcome} ->
        Mix.shell().info("generation: #{outcome}")
        print_manifest(repo.read_view_path)

      {:error, reason} ->
        Mix.raise("generation failed: #{inspect(reason)}")
    end
  end

  defp ensure_started(child) do
    case DynamicSupervisor.start_child(AsyncTokenPrepper.Repo.DynamicSup, child) do
      {:ok, pid} -> {:ok, pid}
      {:error, {:already_started, pid}} -> {:ok, pid}
      other -> other
    end
  end

  defp print_manifest(view_root) do
    path = Path.join(view_root, "context/MANIFEST.json")

    with {:ok, raw} <- File.read(path), {:ok, m} <- Jason.decode(raw) do
      Mix.shell().info(
        "files=#{m["file_count"]} src_est=#{m["total_source_tokens_est"]} " <>
          "view_est=#{m["total_view_tokens_est"]} ratio=#{m["overall_ratio"]}"
      )
    end
  end
end
