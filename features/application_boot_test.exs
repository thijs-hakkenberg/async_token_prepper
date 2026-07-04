defmodule AsyncTokenPrepper.Features.ApplicationBootTest do
  use Cabbage.Feature, async: false, file: "application_boot.feature"

  alias AsyncTokenPrepper.Config.Store

  # --- The supervision tree boots the always-on singletons ---

  defgiven ~r/^the async_token_prepper application is running$/, _matches, state do
    # The application is started by ExUnit's application boot; nothing to do.
    {:ok, state}
  end

  defthen ~r/^the config store process is alive$/, _matches, state do
    assert Process.whereis(AsyncTokenPrepper.Config.Store) |> Process.alive?()
    {:ok, state}
  end

  defthen ~r/^the repo registry process is alive$/, _matches, state do
    assert Process.whereis(AsyncTokenPrepper.Repo.Registry) |> Process.alive?()
    {:ok, state}
  end

  defthen ~r/^the repo dynamic supervisor process is alive$/, _matches, state do
    assert Process.whereis(AsyncTokenPrepper.Repo.DynamicSup) |> Process.alive?()
    {:ok, state}
  end

  # --- Config defaults ---

  defgiven ~r/^a raw config with no explicit query settings$/, _matches, state do
    {:ok, Map.put(state, :raw, %{repos: []})}
  end

  defwhen ~r/^the config is normalised$/, _matches, state do
    try do
      {:ok, Map.put(state, :normalised, Store.normalize(state.raw))}
    rescue
      e -> {:ok, Map.put(state, :error, e)}
    end
  end

  defthen ~r/^the query temperature is 0\.0$/, _matches, state do
    assert state.normalised.query.temperature == 0.0
    {:ok, state}
  end

  defthen ~r/^the llm provider base url points at the local ollama endpoint$/, _matches, state do
    assert state.normalised.llm_provider.base_url =~ "localhost:11434"
    {:ok, state}
  end

  # --- Repo normalisation ---

  defgiven ~r/^a raw config with a repo "(?<id>[^"]+)" at path "(?<path>[^"]+)"$/,
           %{id: id, path: path},
           state do
    raw = %{repos: [%{id: id, path: path}]}
    {:ok, state |> Map.put(:raw, raw) |> Map.put(:repo_id, id) |> Map.put(:src, path)}
  end

  defthen ~r/^the repo "(?<id>[^"]+)" has a read-view path outside the source tree$/,
          %{id: id},
          state do
    repo = Enum.find(state.normalised.repos, &(&1.id == id))
    assert repo
    refute String.starts_with?(repo.read_view_path, Path.expand(state.src) <> "/")
    {:ok, state}
  end

  # --- Feedback-loop rejection ---

  defgiven ~r/^a raw config whose read-view path is inside the watched repo$/, _matches, state do
    raw = %{
      repos: [
        %{id: "loop", path: "/tmp/atp-loop-src", read_view_path: "/tmp/atp-loop-src/read-view"}
      ]
    }

    {:ok, Map.put(state, :raw, raw)}
  end

  defthen ~r/^normalisation raises a feedback-loop error$/, _matches, state do
    assert %ArgumentError{} = state.error
    assert Exception.message(state.error) =~ "feedback loop"
    {:ok, state}
  end
end
