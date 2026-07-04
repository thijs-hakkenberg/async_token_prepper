defmodule AsyncTokenPrepper.Features.PipelineE2ETest do
  use Cabbage.Feature, async: false, file: "pipeline_e2e.feature"

  alias AsyncTokenPrepper.Repo.{WorktreeManager, JobCoordinator, Watcher}
  alias AsyncTokenPrepper.Test.GitSandbox

  # A realistic file with substantial bodies, so eliding them genuinely
  # compresses despite the fixed-size read-view banner overhead.
  @elixir_src """
  defmodule Demo do
    @moduledoc "A demo module with real bodies so skeletonization compresses."

    @spec process(list(), map()) :: {:ok, list()} | {:error, term()}
    def process(items, opts) do
      timeout = Map.get(opts, :timeout, 5_000)
      max_retries = Map.get(opts, :max_retries, 3)

      results =
        Enum.map(items, fn item ->
          item
          |> normalize()
          |> validate(timeout)
          |> transform(max_retries)
        end)

      case Enum.split_with(results, &match?({:ok, _}, &1)) do
        {oks, []} -> {:ok, Enum.map(oks, fn {:ok, v} -> v end)}
        {_oks, errs} -> {:error, errs}
      end
    end

    defp normalize(item), do: String.trim(to_string(item))

    defp validate(item, timeout) when timeout > 0 do
      if byte_size(item) > 0, do: {:ok, item}, else: {:error, :empty}
    end

    defp transform({:ok, item}, retries) when retries > 0 do
      {:ok, String.upcase(item)}
    end

    defp transform(other, _retries), do: other
  end
  """
  @doc_src "# Demo\n\nIntro sentence. Dropped sentence.\n"

  defgiven ~r/^a seeded repo with an Elixir file and a doc$/, _m, state do
    {repo, root} = GitSandbox.create("e2e#{System.unique_integer([:positive])}")
    sha = GitSandbox.commit(repo, %{"lib/demo.ex" => @elixir_src, "README.md" => @doc_src}, "init")
    on_exit(fn -> GitSandbox.cleanup(root) end)

    start_supervised!({WorktreeManager, repo})
    start_supervised!({JobCoordinator, repo})
    {:ok, state |> Map.put(:repo, repo) |> Map.put(:sha, sha)}
  end

  defwhen ~r/^a generation is run$/, _m, state do
    {:ok, Map.put(state, :result, JobCoordinator.run_now(state.repo.id))}
  end

  defgiven ~r/^a generation has been run$/, _m, state do
    assert {:ok, :committed} = JobCoordinator.run_now(state.repo.id)
    {:ok, state}
  end

  defwhen ~r/^a generation is run again$/, _m, state do
    {:ok, Map.put(state, :result, JobCoordinator.run_now(state.repo.id))}
  end

  defthen ~r/^the read-view contains the Elixir file's skeleton$/, _m, state do
    assert "lib/demo.ex" in GitSandbox.view_files(state.repo)
    {:ok, state}
  end

  defthen ~r/^the read-view contains a manifest$/, _m, state do
    assert "context/MANIFEST.json" in GitSandbox.view_files(state.repo)
    {:ok, state}
  end

  defp read_view_file(repo, rel), do: File.read!(Path.join(repo.read_view_path, rel))

  defthen ~r/^the manifest reports the source sha$/, _m, state do
    manifest = Jason.decode!(read_view_file(state.repo, "context/MANIFEST.json"))
    assert manifest["source_sha"] == state.sha
    {:ok, state}
  end

  defthen ~r/^the manifest reports positive compression$/, _m, state do
    manifest = Jason.decode!(read_view_file(state.repo, "context/MANIFEST.json"))
    assert manifest["overall_ratio"] > 0.0
    {:ok, state}
  end

  defthen ~r/^the Elixir skeleton in the read-view omits function bodies$/, _m, state do
    skeleton = read_view_file(state.repo, "lib/demo.ex")
    assert String.contains?(skeleton, "def process(items, opts)")
    refute String.contains?(skeleton, "Map.get(opts, :timeout")
    assert String.contains?(skeleton, "# fidelity: exact")
    {:ok, state}
  end

  defthen ~r/^the generation is a no-op$/, _m, state do
    assert state.result == {:ok, :noop}
    {:ok, state}
  end

  # --- debounce ---

  defgiven ~r/^the watcher debounce is short$/, _m, state do
    prev = Application.get_env(:async_token_prepper, :debounce_ms)
    Application.put_env(:async_token_prepper, :debounce_ms, 80)
    on_exit(fn -> Application.put_env(:async_token_prepper, :debounce_ms, prev) end)

    start_supervised!({Watcher, state.repo})
    {:ok, state}
  end

  defwhen ~r/^five change events arrive in a burst$/, _m, state do
    for _ <- 1..5, do: Watcher.notify(state.repo.id)
    {:ok, state}
  end

  defwhen ~r/^the debounce window passes$/, _m, state do
    # Wait past the 80ms debounce plus generation time.
    Process.sleep(400)
    {:ok, state}
  end

  defthen ~r/^exactly one generation was triggered$/, _m, state do
    assert Watcher.flush_count(state.repo.id) == 1
    {:ok, state}
  end
end
