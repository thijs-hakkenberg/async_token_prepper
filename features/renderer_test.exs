defmodule AsyncTokenPrepper.Features.RendererTest do
  use Cabbage.Feature, async: true, file: "renderer.feature"

  alias AsyncTokenPrepper.Compact.Renderer

  defgiven ~r/^the source file "(?<path>[^"]+)" at sha "(?<sha>[^"]+)" with content:$/,
           %{path: path, sha: sha, doc_string: content},
           state do
    {:ok, state |> Map.put(:path, path) |> Map.put(:sha, sha) |> Map.put(:content, content)}
  end

  defwhen ~r/^the file is rendered$/, _matches, state do
    {:ok, Map.put(state, :rendered, Renderer.render(state.path, state.sha, state.content))}
  end

  defthen ~r/^the rendered fidelity is (?<fid>\w+)$/, %{fid: fid}, state do
    assert state.rendered.fidelity == String.to_existing_atom(fid)
    {:ok, state}
  end

  defthen ~r/^the rendered view has a banner naming language "(?<lang>[^"]+)"$/, %{lang: lang}, state do
    assert String.contains?(state.rendered.view, "# language: #{lang}")
    {:ok, state}
  end

  defthen ~r/^the rendered view has a banner naming source sha "(?<sha>[^"]+)"$/, %{sha: sha}, state do
    assert String.contains?(state.rendered.view, "# source_sha: #{sha}")
    {:ok, state}
  end

  defthen ~r/^the rendered body does not contain "(?<needle>[^"]+)"$/, %{needle: needle}, state do
    refute String.contains?(state.rendered.view, needle)
    {:ok, state}
  end
end
