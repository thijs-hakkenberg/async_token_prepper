defmodule AsyncTokenPrepper.Repo.JobCoordinator do
  @moduledoc """
  Coordinates compaction generations for one repo.

  On a trigger (from the watcher, or an explicit `run_now/1`), it resolves the
  current source sha, runs a `Generation`, and materializes the result through
  the `WorktreeManager`. It tracks the last-indexed sha so a no-op trigger
  (sha unchanged) is cheap, and emits a generation telemetry event.

  Compaction failures for individual files are already absorbed by `Generation`
  (a file that fails to read is skipped), so a generation degrades rather than
  crashes; the last-good read-view commit is retained.
  """

  use GenServer

  alias AsyncTokenPrepper.{Generation, Git}
  alias AsyncTokenPrepper.Repo.WorktreeManager
  alias AsyncTokenPrepper.LLM.HealthGate
  alias AsyncTokenPrepper.Config.Repo

  @spec start_link(Repo.t()) :: GenServer.on_start()
  def start_link(%Repo{} = repo) do
    GenServer.start_link(__MODULE__, repo, name: via(repo.id))
  end

  @doc "Run a generation now (synchronous); returns the outcome."
  @spec run_now(String.t()) ::
          {:ok, :committed | :unchanged | :noop} | {:error, term()}
  def run_now(repo_id), do: GenServer.call(via(repo_id), :run_now, 120_000)

  @doc "The last source sha a generation was run for (nil if none)."
  @spec last_sha(String.t()) :: String.t() | nil
  def last_sha(repo_id), do: GenServer.call(via(repo_id), :last_sha)

  defp via(repo_id),
    do: {:via, Registry, {AsyncTokenPrepper.Repo.Registry, {__MODULE__, repo_id}}}

  @impl true
  def init(%Repo{} = repo), do: {:ok, %{repo: repo, last_sha: nil}}

  @impl true
  def handle_call(:last_sha, _from, state), do: {:reply, state.last_sha, state}

  def handle_call(:run_now, _from, %{repo: repo} = state) do
    case Git.rev_parse(repo.path, repo.source_ref) do
      {:ok, sha} when sha == state.last_sha ->
        {:reply, {:ok, :noop}, state}

      {:ok, sha} ->
        result = generate_and_materialize(repo, sha)
        new_state = if match?({:ok, _}, result), do: %{state | last_sha: sha}, else: state
        {:reply, result, new_state}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  defp generate_and_materialize(%Repo{} = repo, sha) do
    # Only under the advisory profile do we consult the model; probe live so a
    # stale :ok doesn't drive advisory calls at a model that has since gone down.
    health = if repo.profile == :faithful_plus_advisory, do: HealthGate.probe(), else: :ok

    with {:ok, {files, manifest}} <- Generation.run(repo, sha, health: health),
         {:ok, outcome} <- WorktreeManager.materialize(repo.id, files, sha) do
      emit_telemetry(repo, manifest)
      {:ok, outcome}
    end
  end

  defp emit_telemetry(%Repo{id: id}, manifest) do
    :telemetry.execute(
      [:atp, :compact, :generation, :stop],
      %{
        file_count: manifest["file_count"],
        overall_ratio: manifest["overall_ratio"]
      },
      %{repo_id: id}
    )
  end
end
