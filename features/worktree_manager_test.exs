defmodule AsyncTokenPrepper.Features.WorktreeManagerTest do
  use Cabbage.Feature, async: false, file: "worktree_manager.feature"

  alias AsyncTokenPrepper.Repo.WorktreeManager
  alias AsyncTokenPrepper.Test.GitSandbox

  @gen_files [{"lib/demo.skel.ex", "defmodule Demo do\n  def hello\n  # ...\nend\n"}]

  defgiven ~r/^a fresh git repo with an initial commit$/, _matches, state do
    {repo, root} = GitSandbox.create("wt#{System.unique_integer([:positive])}")
    sha = GitSandbox.commit(repo, %{"lib/demo.ex" => "defmodule Demo do\n  def hello, do: :world\nend\n"}, "init")

    on_exit(fn -> GitSandbox.cleanup(root) end)

    start_supervised!({WorktreeManager, repo})
    {:ok, state |> Map.put(:repo, repo) |> Map.put(:sha, sha)}
  end

  defwhen ~r/^the worktree manager bootstraps$/, _matches, state do
    assert :ok = WorktreeManager.bootstrap(state.repo.id)
    {:ok, state}
  end

  defgiven ~r/^the worktree manager has bootstrapped$/, _matches, state do
    assert :ok = WorktreeManager.bootstrap(state.repo.id)
    {:ok, state}
  end

  defthen ~r/^the read-view worktree exists$/, _matches, state do
    # In a linked worktree, `.git` is a file (a gitdir pointer), not a directory.
    assert File.exists?(Path.join(state.repo.read_view_path, ".git"))
    {:ok, state}
  end

  defthen ~r/^the source repo is still on branch "(?<branch>[^"]+)"$/, %{branch: branch}, state do
    assert GitSandbox.source_branch(state.repo) == branch
    {:ok, state}
  end

  defthen ~r/^the source working tree is clean$/, _matches, state do
    {out, 0} = System.cmd("git", ["status", "--short"], cd: state.repo.path)
    assert String.trim(out) == ""
    {:ok, state}
  end

  defwhen ~r/^a generation is materialized from the current source sha$/, _matches, state do
    assert {:ok, :committed} = WorktreeManager.materialize(state.repo.id, @gen_files, state.sha)
    {:ok, state}
  end

  defthen ~r/^the read-view has a commit mentioning the source sha$/, _matches, state do
    log = GitSandbox.view_log(state.repo)
    assert Enum.any?(log, &String.contains?(&1, state.sha))
    {:ok, state}
  end

  defthen ~r/^the materialized view files are present$/, _matches, state do
    files = GitSandbox.view_files(state.repo)
    assert "lib/demo.skel.ex" in files
    {:ok, state}
  end

  defgiven ~r/^a generation has been materialized$/, _matches, state do
    assert {:ok, :committed} = WorktreeManager.materialize(state.repo.id, @gen_files, state.sha)
    {:ok, state}
  end

  defwhen ~r/^the same generation is materialized again$/, _matches, state do
    {:ok, Map.put(state, :result, WorktreeManager.materialize(state.repo.id, @gen_files, state.sha))}
  end

  defthen ~r/^no new read-view commit is created$/, _matches, state do
    assert state.result == {:ok, :unchanged}
    assert length(GitSandbox.view_log(state.repo)) == 1
    {:ok, state}
  end

  defwhen ~r/^the source changes and a new generation is materialized$/, _matches, state do
    new_sha =
      GitSandbox.commit(
        state.repo,
        %{"lib/demo.ex" => "defmodule Demo do\n  def hello, do: :changed\nend\n"},
        "change"
      )

    new_files = [{"lib/demo.skel.ex", "defmodule Demo do\n  def hello\n  # changed ...\nend\n"}]
    assert {:ok, :committed} = WorktreeManager.materialize(state.repo.id, new_files, new_sha)
    {:ok, state}
  end

  defthen ~r/^the read-view has two commits$/, _matches, state do
    assert length(GitSandbox.view_log(state.repo)) == 2
    {:ok, state}
  end
end
