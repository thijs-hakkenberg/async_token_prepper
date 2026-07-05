defmodule AsyncTokenPrepper.Transcript.Locator do
  @moduledoc """
  Finds the Claude Code transcript files for a repo.

  Claude Code stores transcripts under `~/.claude/projects/<slug>/*.jsonl`, where
  `<slug>` is the repo's absolute path with every run of non-alphanumeric
  characters replaced by a single `-` (so `/Users/x/async_token_prepper` becomes
  `-Users-x-async-token-prepper`).

  `projects_dir` is injectable so tests can point at a fixture tree.
  """

  @doc "The Claude Code slug for an absolute repo path."
  @spec slug(String.t()) :: String.t()
  def slug(abs_path) do
    abs_path
    |> Path.expand()
    |> String.replace(~r/[^A-Za-z0-9]+/, "-")
  end

  @doc """
  List transcript `.jsonl` paths for `repo_path`. Returns `[]` if the slug dir
  does not exist. `opts[:projects_dir]` overrides the default `~/.claude/projects`.
  """
  @spec transcripts(String.t(), keyword()) :: [String.t()]
  def transcripts(repo_path, opts \\ []) do
    projects_dir = Keyword.get(opts, :projects_dir, default_projects_dir())
    dir = Path.join(projects_dir, slug(repo_path))

    case File.dir?(dir) do
      true ->
        dir
        |> Path.join("*.jsonl")
        |> Path.wildcard()
        |> Enum.sort()

      false ->
        []
    end
  end

  defp default_projects_dir do
    Path.expand("~/.claude/projects")
  end
end
