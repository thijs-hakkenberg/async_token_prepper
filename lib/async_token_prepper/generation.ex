defmodule AsyncTokenPrepper.Generation do
  @moduledoc """
  Runs one full compaction generation for a repo:

    1. list tracked files at the source sha (via git, honouring include/exclude),
    2. read each file's content at that sha (without checking it out),
    3. render each into its read-view form,
    4. assemble the view files plus `context/MANIFEST.json`.

  Returns the materialization payload (list of `{view_path, content}`) and the
  manifest map. The `Coordinator` then hands the payload to the `WorktreeManager`
  to commit. This module performs no git mutation and no process state, so it is
  directly unit-testable against a `GitSandbox`.
  """

  alias AsyncTokenPrepper.{Git, Manifest}
  alias AsyncTokenPrepper.Compact.Renderer
  alias AsyncTokenPrepper.Config.Repo

  @doc "Produce `{files, manifest}` for a generation at `source_sha`."
  @spec run(Repo.t(), String.t(), keyword()) ::
          {:ok, {[{String.t(), iodata()}], map()}} | {:error, term()}
  def run(%Repo{} = repo, source_sha, opts \\ []) do
    health = Keyword.get(opts, :health, :ok)

    with {:ok, paths} <- Git.ls_files(repo.path, source_sha) do
      rendered =
        paths
        |> filter_paths(repo)
        |> Enum.flat_map(fn path ->
          case Git.show(repo.path, source_sha, path) do
            {:ok, content} -> [Renderer.render(path, source_sha, content)]
            {:error, _} -> []
          end
        end)

      view_files =
        rendered
        |> Enum.map(fn r -> {Manifest.view_path(r), r.view} end)

      manifest = Manifest.build(rendered, source_sha, health)
      files = view_files ++ [{"context/MANIFEST.json", Manifest.encode(manifest)}]

      {:ok, {files, manifest}}
    end
  end

  # Keep files matching any include glob and no exclude glob. Globs are matched
  # with :fnmatch semantics against the repo-relative path.
  defp filter_paths(paths, %Repo{include: includes, exclude: excludes}) do
    Enum.filter(paths, fn path ->
      included?(path, includes) and not excluded?(path, excludes)
    end)
  end

  defp included?(_path, []), do: true
  defp included?(path, globs), do: Enum.any?(globs, &match_glob?(path, &1))

  defp excluded?(_path, []), do: false
  defp excluded?(path, globs), do: Enum.any?(globs, &match_glob?(path, &1))

  # Translate a glob to a regex: `**/` and `**` match any depth, `*` matches
  # within a path segment.
  defp match_glob?(path, glob) do
    regex =
      glob
      |> Regex.escape()
      |> String.replace("\\*\\*/", ".*")
      |> String.replace("\\*\\*", ".*")
      |> String.replace("\\*", "[^/]*")

    Regex.match?(~r/^#{regex}$/, path)
  end
end
