defmodule AsyncTokenPrepper.Repo.WorktreeManager do
  @moduledoc """
  Owns the `ctx/read-view` git worktree for one repo and is the ONLY process
  that shells out to git for that repo — so all git mutation is serialized
  through this GenServer's mailbox, with no global lock and full parallelism
  across repos.

  Responsibilities:

    * Bootstrap an orphan `ctx/read-view` branch in a worktree that lives
      OUTSIDE the source tree (so it never triggers the source's file watcher).
    * Materialize a generation: write the rendered view files, then commit only
      if the tree actually changed, with the source sha embedded in the message
      (the staleness contract).
    * Never touch the agent's working tree — the source is read via `git show`.

  A git failure (e.g. an external `index.lock`) returns `{:error, ...}` rather
  than crashing, so the caller can retry/back off.
  """

  use GenServer

  alias AsyncTokenPrepper.Git
  alias AsyncTokenPrepper.Config.Repo

  # --- client API ---

  @spec start_link(Repo.t()) :: GenServer.on_start()
  def start_link(%Repo{} = repo) do
    GenServer.start_link(__MODULE__, repo, name: via(repo.id))
  end

  @doc "Ensure the orphan read-view branch + worktree exist (idempotent)."
  @spec bootstrap(String.t()) :: :ok | {:error, term()}
  def bootstrap(repo_id), do: GenServer.call(via(repo_id), :bootstrap, 30_000)

  @doc """
  Materialize a generation. `files` is a list of `{relative_path, content}`;
  `source_sha` labels the commit. Returns `{:ok, :committed}` when a new commit
  was made, `{:ok, :unchanged}` when the tree was identical.
  """
  @spec materialize(String.t(), [{String.t(), iodata()}], String.t()) ::
          {:ok, :committed | :unchanged} | {:error, term()}
  def materialize(repo_id, files, source_sha) do
    GenServer.call(via(repo_id), {:materialize, files, source_sha}, 60_000)
  end

  @doc "Resolve the configured source ref to a sha."
  @spec source_sha(String.t()) :: {:ok, String.t()} | {:error, term()}
  def source_sha(repo_id), do: GenServer.call(via(repo_id), :source_sha)

  defp via(repo_id),
    do: {:via, Registry, {AsyncTokenPrepper.Repo.Registry, {__MODULE__, repo_id}}}

  # --- server ---

  @impl true
  def init(%Repo{} = repo) do
    {:ok, %{repo: repo}}
  end

  @impl true
  def handle_call(:bootstrap, _from, %{repo: repo} = state) do
    {:reply, do_bootstrap(repo), state}
  end

  def handle_call(:source_sha, _from, %{repo: repo} = state) do
    {:reply, Git.rev_parse(repo.path, repo.source_ref), state}
  end

  def handle_call({:materialize, files, source_sha}, _from, %{repo: repo} = state) do
    {:reply, do_materialize(repo, files, source_sha), state}
  end

  # --- bootstrap ---

  defp do_bootstrap(%Repo{} = repo) do
    cond do
      not Git.repo?(repo.path) ->
        {:error, :not_a_git_repo}

      File.exists?(Path.join(repo.read_view_path, ".git")) or worktree_registered?(repo) ->
        :ok

      true ->
        create_orphan_worktree(repo)
    end
  end

  defp worktree_registered?(%Repo{} = repo) do
    case Git.run(repo.path, ["worktree", "list", "--porcelain"]) do
      {:ok, out} -> String.contains?(out, Path.expand(repo.read_view_path))
      _ -> false
    end
  end

  defp create_orphan_worktree(%Repo{} = repo) do
    File.mkdir_p!(Path.dirname(repo.read_view_path))
    # Prune any stale registration for this path, then add a detached worktree
    # and convert it to an orphan branch so it carries none of the source blobs.
    _ = Git.run(repo.path, ["worktree", "prune"])

    with {:ok, _} <- Git.run(repo.path, ["worktree", "add", "--detach", repo.read_view_path]),
         {:ok, _} <- Git.run(repo.read_view_path, ["checkout", "--orphan", repo.read_view_branch]),
         :ok <- clear_worktree(repo.read_view_path) do
      :ok
    else
      {:error, reason} -> {:error, reason}
    end
  end

  # Remove everything the detached checkout populated, so the orphan starts empty.
  defp clear_worktree(path) do
    _ = Git.run(path, ["rm", "-rf", "--quiet", "."])

    path
    |> File.ls!()
    |> Enum.reject(&(&1 == ".git"))
    |> Enum.each(&File.rm_rf!(Path.join(path, &1)))

    :ok
  end

  # --- materialize ---

  defp do_materialize(%Repo{} = repo, files, source_sha) do
    view = repo.read_view_path

    with :ok <- ensure_bootstrapped(repo),
         :ok <- wipe_tracked(view),
         :ok <- write_files(view, files),
         {:ok, _} <- Git.run(view, ["add", "-A"]) do
      commit_if_changed(view, source_sha)
    end
  end

  defp ensure_bootstrapped(%Repo{read_view_path: view} = repo) do
    if File.exists?(Path.join(view, ".git")) or worktree_registered?(repo),
      do: :ok,
      else: do_bootstrap(repo)
  end

  # Clear previously materialized files so deletions in the source propagate.
  # Keeps `.git`. This makes each generation a clean snapshot.
  defp wipe_tracked(view) do
    view
    |> File.ls!()
    |> Enum.reject(&(&1 == ".git"))
    |> Enum.each(&File.rm_rf!(Path.join(view, &1)))

    :ok
  end

  defp write_files(view, files) do
    Enum.each(files, fn {rel, content} ->
      dest = Path.join(view, rel)
      File.mkdir_p!(Path.dirname(dest))
      File.write!(dest, content)
    end)

    :ok
  end

  defp commit_if_changed(view, source_sha) do
    # `diff --cached --quiet` exits 0 when nothing is staged to commit.
    case Git.run(view, ["diff", "--cached", "--quiet"]) do
      {:ok, _} ->
        {:ok, :unchanged}

      {:error, {1, _}} ->
        case Git.run(view, ["commit", "-m", "read-view @ #{source_sha}"]) do
          {:ok, _} -> {:ok, :committed}
          {:error, reason} -> {:error, reason}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end
end
