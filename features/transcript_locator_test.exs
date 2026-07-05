defmodule AsyncTokenPrepper.Features.TranscriptLocatorTest do
  use Cabbage.Feature, async: false, file: "transcript_locator.feature"

  alias AsyncTokenPrepper.Transcript.Locator

  defgiven ~r/^the repo path "(?<path>[^"]+)"$/, %{path: path}, state do
    {:ok, Map.put(state, :path, path)}
  end

  defwhen ~r/^the slug is computed$/, _m, state do
    {:ok, Map.put(state, :slug, Locator.slug(state.path))}
  end

  defthen ~r/^the slug is "(?<slug>[^"]+)"$/, %{slug: slug}, state do
    assert state.slug == slug
    {:ok, state}
  end

  defgiven ~r/^a fixture projects dir with a transcript for "(?<repo>[^"]+)"$/, %{repo: repo}, state do
    base = Path.join(System.tmp_dir!(), "atp-projects-#{System.unique_integer([:positive])}")
    dir = Path.join(base, Locator.slug(repo))
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "session.jsonl"), ~s({"type":"system"}\n))
    on_exit(fn -> File.rm_rf!(base) end)
    {:ok, Map.put(state, :projects_dir, base)}
  end

  defwhen ~r/^transcripts are located for "(?<repo>[^"]+)"$/, %{repo: repo}, state do
    found = Locator.transcripts(repo, projects_dir: state.projects_dir)
    {:ok, Map.put(state, :found, found)}
  end

  defthen ~r/^one transcript file is found$/, _m, state do
    assert length(state.found) == 1
    {:ok, state}
  end

  defthen ~r/^no transcript files are found$/, _m, state do
    assert state.found == []
    {:ok, state}
  end
end
