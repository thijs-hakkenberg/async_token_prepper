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

  alias AsyncTokenPrepper.{Git, Manifest, Advisor}
  alias AsyncTokenPrepper.Compact.{Renderer, Rendered}
  alias AsyncTokenPrepper.Transcript.{Locator, Digest}
  alias AsyncTokenPrepper.Config.Repo

  @doc """
  Produce `{files, manifest}` for a generation at `source_sha`.

  Options:
    * `:health` — LLM health verdict (`:ok | :degraded`), recorded in the manifest.
    * `:provider` — LLM provider module (injectable for tests).
    * `:projects_dir` — Claude Code projects dir (injectable for transcript tests).

  When the repo's profile is `:faithful_plus_advisory` and health is `:ok`, each
  eligible view gets a gated advisory prose block appended, and — when
  `compact_transcripts` is set — the repo's conversation transcripts are compacted
  into `context/conversations/<session>.md` (deterministic facts always; the
  advisory summary is gated the same way).
  """
  @spec run(Repo.t(), String.t(), keyword()) ::
          {:ok, {[{String.t(), iodata()}], map()}} | {:error, term()}
  def run(%Repo{} = repo, source_sha, opts \\ []) do
    health = Keyword.get(opts, :health, :ok)
    advisory? = repo.profile == :faithful_plus_advisory and health == :ok

    with {:ok, paths} <- Git.ls_files(repo.path, source_sha) do
      rendered =
        paths
        |> filter_paths(repo)
        |> Enum.flat_map(fn path ->
          case Git.show(repo.path, source_sha, path) do
            {:ok, content} ->
              [maybe_advise(Renderer.render(path, source_sha, content), advisory?, opts)]

            {:error, _} ->
              []
          end
        end)

      view_files = Enum.map(rendered, fn r -> {Manifest.view_path(r), r.view} end)
      conversation_files = compact_transcripts(repo, advisory?, opts)

      manifest = Manifest.build(rendered, source_sha, health)
      manifest = Map.put(manifest, "conversations", Enum.map(conversation_files, &elem(&1, 0)))

      files =
        view_files ++
          conversation_files ++
          [{"context/MANIFEST.json", Manifest.encode(manifest)}]

      {:ok, {files, manifest}}
    end
  end

  # Append gated advisory prose to code/doc views. Only for languages where a
  # prose summary adds value; skipped entirely if the model declines (:skip).
  defp maybe_advise(%Rendered{} = r, false, _opts), do: r

  defp maybe_advise(%Rendered{language: lang} = r, true, opts)
       when lang in [:elixir, :typescript, :markdown] do
    kind = if lang == :markdown, do: :doc, else: :module

    case Advisor.summarize(r.view, kind, opts) do
      {:ok, prose} -> Rendered.append_advisory(r, prose)
      :skip -> r
    end
  end

  defp maybe_advise(%Rendered{} = r, true, _opts), do: r

  # Compact the repo's transcripts into context/conversations/<session>.md.
  # Returns [{view_path, content}]. Empty when disabled or none found.
  defp compact_transcripts(%Repo{compact_transcripts: false}, _advisory?, _opts), do: []

  defp compact_transcripts(%Repo{} = repo, advisory?, opts) do
    locator_opts = Keyword.take(opts, [:projects_dir])

    repo.path
    |> Locator.transcripts(locator_opts)
    |> Enum.map(fn path ->
      {session_id, md} = Digest.compact(path, Keyword.put(opts, :advisory, advisory?))
      {"context/conversations/#{session_id}.md", md}
    end)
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
