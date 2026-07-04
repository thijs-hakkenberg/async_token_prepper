defmodule AsyncTokenPrepper.Config.Repo do
  @moduledoc """
  A normalised per-repo config entry.

  The `profile` field is the faithfulness knob:

    * `:faithful` — deterministic passes only; the LLM is never invoked
      (the safe default).
    * `:faithful_plus_advisory` — additionally emits gated, clearly-labelled
      LLM prose alongside the ground-truth output.
  """

  @enforce_keys [:id, :path]
  defstruct id: nil,
            path: nil,
            source_ref: "HEAD",
            read_view_branch: "ctx/read-view",
            read_view_path: nil,
            include: ["**"],
            exclude: ["_build/**", "deps/**", "node_modules/**", ".git/**"],
            languages: [:elixir, :typescript, :markdown],
            compact_transcripts: true,
            profile: :faithful

  @type profile :: :faithful | :faithful_plus_advisory

  @type t :: %__MODULE__{
          id: String.t(),
          path: String.t(),
          source_ref: String.t(),
          read_view_branch: String.t(),
          read_view_path: String.t(),
          include: [String.t()],
          exclude: [String.t()],
          languages: [atom()],
          compact_transcripts: boolean(),
          profile: profile()
        }

  @doc """
  Build a struct from a raw map, resolving the read-view worktree path under
  `cache_root` when not explicitly provided.
  """
  @spec new(map(), String.t()) :: t()
  def new(raw, cache_root) do
    raw = Map.new(raw)
    id = fetch!(raw, :id)
    path = Path.expand(fetch!(raw, :path))

    read_view_path =
      raw
      |> Map.get(:read_view_path)
      |> case do
        nil -> Path.join([cache_root, id, "read-view"])
        p -> Path.expand(p)
      end

    struct(__MODULE__, Map.merge(raw, %{id: id, path: path, read_view_path: read_view_path}))
  end

  defp fetch!(map, key) do
    case Map.fetch(map, key) do
      {:ok, val} -> val
      :error -> raise ArgumentError, "repo config missing required key #{inspect(key)}"
    end
  end
end
