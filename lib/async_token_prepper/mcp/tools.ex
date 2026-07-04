defmodule AsyncTokenPrepper.MCP.Tools do
  @moduledoc """
  The read-view tools exposed over MCP, implemented as pure functions over a
  read-view worktree directory so they are directly testable.

  The point of the MCP surface (vs. the agent reading files directly) is that
  every `read_view` result carries `{source_sha, generated_at, fidelity}` so the
  agent knows how stale and how trustworthy the skeleton is — and whether to
  fall back to the real file for an exact answer.
  """

  @doc "List the tool definitions in MCP `tools/list` shape."
  @spec definitions() :: [map()]
  def definitions do
    [
      %{
        "name" => "list_view",
        "description" => "List files available in the compacted read-view, with fidelity.",
        "inputSchema" => %{"type" => "object", "properties" => %{}}
      },
      %{
        "name" => "get_manifest",
        "description" => "Return the read-view manifest (source sha, totals, per-file metadata).",
        "inputSchema" => %{"type" => "object", "properties" => %{}}
      },
      %{
        "name" => "read_view",
        "description" =>
          "Read one file's compacted view. Returns the skeleton plus staleness/fidelity metadata. " <>
            "For an exact answer, fall back to the real source file.",
        "inputSchema" => %{
          "type" => "object",
          "properties" => %{"path" => %{"type" => "string"}},
          "required" => ["path"]
        }
      }
    ]
  end

  @doc "List view files with their fidelity from the manifest."
  @spec list_view(String.t()) :: {:ok, [map()]} | {:error, term()}
  def list_view(view_root) do
    with {:ok, manifest} <- get_manifest(view_root) do
      files =
        manifest
        |> Map.get("files", [])
        |> Enum.map(&Map.take(&1, ["view_path", "language", "fidelity", "view_tokens_est"]))

      {:ok, files}
    end
  end

  @doc "Read and decode the manifest."
  @spec get_manifest(String.t()) :: {:ok, map()} | {:error, term()}
  def get_manifest(view_root) do
    path = Path.join(view_root, "context/MANIFEST.json")

    with {:ok, raw} <- File.read(path),
         {:ok, manifest} <- Jason.decode(raw) do
      {:ok, manifest}
    else
      {:error, :enoent} -> {:error, :no_manifest}
      other -> other
    end
  end

  @doc """
  Read one file's compacted view plus staleness/fidelity metadata. Returns
  `{:error, :not_in_view}` for a path not present in the current generation.
  """
  @spec read_view(String.t(), String.t()) :: {:ok, map()} | {:error, term()}
  def read_view(view_root, rel_path) do
    with {:ok, manifest} <- get_manifest(view_root),
         entry when not is_nil(entry) <- find_entry(manifest, rel_path),
         {:ok, content} <- File.read(Path.join(view_root, entry["view_path"])) do
      {:ok,
       %{
         "path" => rel_path,
         "content" => content,
         "fidelity" => entry["fidelity"],
         "source_sha" => entry["source_sha"] || manifest["source_sha"],
         "language" => entry["language"],
         "note" =>
           "Read-only compacted view; bodies may be elided. For an exact answer, read the real source file."
       }}
    else
      nil -> {:error, :not_in_view}
      {:error, reason} -> {:error, reason}
    end
  end

  defp find_entry(manifest, rel_path) do
    manifest
    |> Map.get("files", [])
    |> Enum.find(&(&1["source_path"] == rel_path or &1["view_path"] == rel_path))
  end
end
