defmodule AsyncTokenPrepper.Features.TreeSitterSkeletonizerTest do
  use Cabbage.Feature, async: true, file: "treesitter_skeletonizer.feature"

  alias AsyncTokenPrepper.Compact.Skeletonizer.TreeSitter

  defgiven ~r/^the TypeScript source:$/, %{doc_string: source}, state do
    {:ok, Map.put(state, :source, source)}
  end

  defwhen ~r/^it is skeletonized with tree-sitter$/, _m, state do
    {:ok, skeleton, fidelity} = TreeSitter.skeletonize(state.source)
    {:ok, state |> Map.put(:skeleton, skeleton) |> Map.put(:fidelity, fidelity)}
  end

  defthen ~r/^the fidelity is (?<fid>\w+)$/, %{fid: fid}, state do
    assert state.fidelity == String.to_existing_atom(fid)
    {:ok, state}
  end

  defthen ~r/^the skeleton contains "(?<needle>[^"]+)"$/, %{needle: needle}, state do
    assert String.contains?(state.skeleton, needle),
           "expected skeleton to contain #{inspect(needle)}\n--- skeleton ---\n#{state.skeleton}"

    {:ok, state}
  end

  defthen ~r/^the skeleton does not contain "(?<needle>[^"]+)"$/, %{needle: needle}, state do
    refute String.contains?(state.skeleton, needle),
           "expected skeleton NOT to contain #{inspect(needle)}\n--- skeleton ---\n#{state.skeleton}"

    {:ok, state}
  end

  defthen ~r/^every emitted signature line is verbatim from the source$/, _m, state do
    # Token-level faithfulness: each non-marker skeleton line, trimmed, must be a
    # trimmed line of the source (tree-sitter re-indents but never rewrites tokens).
    source_lines =
      state.source
      |> String.split("\n")
      |> Enum.map(&String.trim/1)
      |> MapSet.new()

    offenders =
      state.skeleton
      |> String.split("\n")
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == "" or &1 == "// ..." or &1 == "{" or &1 == "}"))
      |> Enum.reject(&MapSet.member?(source_lines, &1))

    assert offenders == [],
           "these skeleton lines are not verbatim source lines: #{inspect(offenders)}\n--- skeleton ---\n#{state.skeleton}"

    {:ok, state}
  end
end
