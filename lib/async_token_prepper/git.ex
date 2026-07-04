defmodule AsyncTokenPrepper.Git do
  @moduledoc """
  Thin, side-effecting wrapper around the `git` CLI.

  Every call shells out via `System.cmd/3` with an explicit working directory and
  no shell interpolation (args are passed as a list). We deliberately avoid a
  libgit2 NIF: a NIF segfault would violate the harness's fault-isolation
  guarantee, and worktree support in wrappers is patchy.

  Functions return `{:ok, output}` / `{:error, {code, output}}` so callers can
  gate on git failures (e.g. an `index.lock` held by an external git) and back
  off rather than crash.
  """

  @type result :: {:ok, String.t()} | {:error, {non_neg_integer(), String.t()}}

  @doc "Run a git command in `dir` with the given argument list."
  @spec run(String.t(), [String.t()]) :: result()
  def run(dir, args) when is_binary(dir) and is_list(args) do
    case System.cmd("git", args, cd: dir, stderr_to_stdout: true) do
      {out, 0} -> {:ok, String.trim_trailing(out)}
      {out, code} -> {:error, {code, String.trim_trailing(out)}}
    end
  end

  @doc "Resolve a ref to its full SHA."
  @spec rev_parse(String.t(), String.t()) :: {:ok, String.t()} | {:error, term()}
  def rev_parse(dir, ref) do
    with {:ok, sha} <- run(dir, ["rev-parse", ref]), do: {:ok, sha}
  end

  @doc "Is `dir` inside a git work tree?"
  @spec repo?(String.t()) :: boolean()
  def repo?(dir) do
    match?({:ok, "true"}, run(dir, ["rev-parse", "--is-inside-work-tree"]))
  end

  @doc "Names of files changed between two shas (both tracked). Empty list on identical shas."
  @spec changed_files(String.t(), String.t(), String.t()) ::
          {:ok, [String.t()]} | {:error, term()}
  def changed_files(dir, from_sha, to_sha) do
    with {:ok, out} <- run(dir, ["diff", "--name-only", "#{from_sha}..#{to_sha}"]) do
      {:ok, out |> String.split("\n", trim: true)}
    end
  end

  @doc "List all tracked file paths at a given ref."
  @spec ls_files(String.t(), String.t()) :: {:ok, [String.t()]} | {:error, term()}
  def ls_files(dir, ref) do
    with {:ok, out} <- run(dir, ["ls-tree", "-r", "--name-only", ref]) do
      {:ok, out |> String.split("\n", trim: true)}
    end
  end

  @doc "Read a file's content at a ref (via git, without checking it out)."
  @spec show(String.t(), String.t(), String.t()) :: {:ok, String.t()} | {:error, term()}
  def show(dir, ref, path) do
    run(dir, ["show", "#{ref}:#{path}"])
  end

  @doc "Blob sha of a file at a ref (for incremental change detection)."
  @spec blob_sha(String.t(), String.t(), String.t()) :: {:ok, String.t()} | {:error, term()}
  def blob_sha(dir, ref, path) do
    with {:ok, out} <- run(dir, ["rev-parse", "#{ref}:#{path}"]), do: {:ok, out}
  end

  @doc """
  Is `ancestor` an ancestor of `descendant`? Used to detect non-fast-forward
  moves (rebase / force-push) of the source ref, which require a full re-index.
  """
  @spec ancestor?(String.t(), String.t(), String.t()) :: boolean()
  def ancestor?(dir, ancestor, descendant) do
    match?({:ok, _}, run(dir, ["merge-base", "--is-ancestor", ancestor, descendant]))
  end
end
