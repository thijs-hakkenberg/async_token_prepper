defmodule AsyncTokenPrepper.Config.Store do
  @moduledoc """
  Holds the loaded harness configuration (global settings + per-repo entries).

  Config is read from the application environment at boot and can be replaced at
  runtime via `put/1` for hot-reload. Repo entries are normalised into
  `AsyncTokenPrepper.Config.Repo` structs so downstream processes never touch
  raw maps.
  """

  use Agent

  alias AsyncTokenPrepper.Config.Repo

  @type t :: %{
          cache_root: String.t(),
          llm_provider: map(),
          query: map(),
          embed_model: String.t() | nil,
          llm_concurrency: pos_integer(),
          debounce_ms: pos_integer(),
          repos: [Repo.t()]
        }

  @defaults %{
    cache_root: "~/.cache/async_token_prepper",
    llm_provider: %{
      name: "ollama",
      base_url: "http://localhost:11434/v1",
      model: "hf.co/yuxinlu1/gemma-4-12B-coder-fable5-composer2.5-v1-GGUF:latest"
    },
    # receive_timeout suits a local 12B coder model on Apple Silicon (1-3 min/call).
    query: %{temperature: 0.0, max_tokens: 1024, receive_timeout: 300_000},
    embed_model: "nomic-embed-text",
    llm_concurrency: 1,
    debounce_ms: 1500,
    repos: []
  }

  @spec start_link(keyword()) :: Agent.on_start()
  def start_link(opts) do
    initial = Keyword.get(opts, :config, from_env())
    Agent.start_link(fn -> normalize(initial) end, name: __MODULE__)
  end

  @doc "Return the whole normalised config map."
  @spec all() :: t()
  def all, do: Agent.get(__MODULE__, & &1)

  @doc "Fetch a single top-level config key."
  @spec get(atom()) :: term()
  def get(key), do: Agent.get(__MODULE__, &Map.get(&1, key))

  @doc "List configured repos as normalised structs."
  @spec repos() :: [Repo.t()]
  def repos, do: get(:repos)

  @doc "Look up one repo by its id."
  @spec repo(String.t()) :: Repo.t() | nil
  def repo(id), do: Enum.find(repos(), &(&1.id == id))

  @doc "Replace the config at runtime (hot-reload)."
  @spec put(map()) :: :ok
  def put(config), do: Agent.update(__MODULE__, fn _ -> normalize(config) end)

  @doc """
  Normalise a raw config map: fill defaults, expand `cache_root`, and turn repo
  maps into structs. Also validates that no repo's read-view cache path overlaps
  a watched source tree (which would create an FS-watch feedback loop).
  """
  @spec normalize(map()) :: t()
  def normalize(raw) do
    merged = Map.merge(@defaults, Map.new(raw))
    cache_root = Path.expand(merged.cache_root)

    repos =
      merged.repos
      |> Enum.map(&Repo.new(&1, cache_root))

    validate_no_overlap!(repos)

    %{merged | cache_root: cache_root, repos: repos}
  end

  defp from_env do
    Application.get_all_env(:async_token_prepper)
    |> Map.new()
  end

  defp validate_no_overlap!(repos) do
    for %Repo{path: src, read_view_path: view} <- repos do
      src = Path.expand(src)
      view = Path.expand(view)

      if String.starts_with?(view, src <> "/") or view == src do
        raise ArgumentError,
              "read-view path #{view} is inside watched repo #{src}; " <>
                "this would create an FS-watch feedback loop. Move cache_root outside the repo."
      end
    end

    :ok
  end
end
