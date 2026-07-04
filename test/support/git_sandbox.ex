defmodule AsyncTokenPrepper.Test.GitSandbox do
  @moduledoc """
  Builds throwaway git repositories under a temp dir for integration tests.

  Each sandbox is a real git repo the tests can commit into, plus a cache root
  for the read-view worktree that lives outside the source tree. Callers are
  responsible for cleanup via `cleanup/1` (typically in an `on_exit`).
  """

  alias AsyncTokenPrepper.Config.Repo

  @doc "Create a fresh sandbox and return {repo_struct, root_dir}."
  @spec create(String.t()) :: {Repo.t(), String.t()}
  def create(id) do
    root = mk_tmp(id)
    src = Path.join(root, "src")
    cache = Path.join(root, "cache")
    File.mkdir_p!(src)
    File.mkdir_p!(cache)

    git!(src, ["init", "--initial-branch=main"])
    git!(src, ["config", "user.email", "test@atp.local"])
    git!(src, ["config", "user.name", "ATP Test"])

    repo =
      Repo.new(
        %{id: id, path: src, read_view_path: Path.join([cache, id, "read-view"])},
        cache
      )

    {repo, root}
  end

  @doc "Write files (map path=>content) and commit them; returns the new sha."
  @spec commit(Repo.t(), map(), String.t()) :: String.t()
  def commit(%Repo{path: src}, files, message) do
    Enum.each(files, fn {rel, content} ->
      dest = Path.join(src, rel)
      File.mkdir_p!(Path.dirname(dest))
      File.write!(dest, content)
    end)

    git!(src, ["add", "-A"])
    git!(src, ["commit", "-m", message])
    {sha, 0} = System.cmd("git", ["rev-parse", "HEAD"], cd: src)
    String.trim(sha)
  end

  @doc "Read-view branch commit subjects, newest first."
  @spec view_log(Repo.t()) :: [String.t()]
  def view_log(%Repo{read_view_path: view}) do
    case System.cmd("git", ["log", "--format=%s"], cd: view, stderr_to_stdout: true) do
      {out, 0} -> out |> String.split("\n", trim: true)
      _ -> []
    end
  end

  @doc "Files present in the read-view worktree (excluding .git)."
  @spec view_files(Repo.t()) :: [String.t()]
  def view_files(%Repo{read_view_path: view}) do
    view
    |> Path.join("**/*")
    |> Path.wildcard(match_dot: false)
    |> Enum.filter(&File.regular?/1)
    |> Enum.map(&Path.relative_to(&1, view))
    |> Enum.reject(&String.starts_with?(&1, ".git"))
    |> Enum.sort()
  end

  @doc "Current branch of the source repo (to assert it was never disturbed)."
  @spec source_branch(Repo.t()) :: String.t()
  def source_branch(%Repo{path: src}) do
    {out, 0} = System.cmd("git", ["branch", "--show-current"], cd: src)
    String.trim(out)
  end

  @doc "Remove a sandbox root."
  @spec cleanup(String.t()) :: :ok
  def cleanup(root) do
    File.rm_rf!(root)
    :ok
  end

  defp mk_tmp(id) do
    base = System.tmp_dir!()
    uniq = System.unique_integer([:positive])
    path = Path.join(base, "atp-sandbox-#{id}-#{uniq}")
    File.mkdir_p!(path)
    path
  end

  defp git!(dir, args) do
    case System.cmd("git", args, cd: dir, stderr_to_stdout: true) do
      {_out, 0} -> :ok
      {out, code} -> raise "git #{inspect(args)} failed (#{code}): #{out}"
    end
  end
end
