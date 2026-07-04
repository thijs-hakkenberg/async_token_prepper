defmodule AsyncTokenPrepper.Features.LineBasedSkeletonizerTest do
  use Cabbage.Feature, async: true, file: "linebased_skeletonizer.feature"

  alias AsyncTokenPrepper.Compact.Skeletonizer.LineBased

  defgiven ~r/^the TypeScript source:$/, %{doc_string: source}, state do
    {:ok, Map.put(state, :source, source)}
  end

  defwhen ~r/^it is skeletonized as typescript$/, _matches, state do
    {:ok, skeleton, fidelity} = LineBased.skeletonize(state.source)
    {:ok, state |> Map.put(:skeleton, skeleton) |> Map.put(:fidelity, fidelity)}
  end

  defthen ~r/^the fidelity is (?<fid>\w+)$/, %{fid: fid}, state do
    assert state.fidelity == String.to_existing_atom(fid)
    {:ok, state}
  end

  defthen ~r/^every emitted non-marker line is verbatim from the source$/, _matches, state do
    marker = LineBased.elision_marker(:typescript)
    source_lines = MapSet.new(String.split(state.source, "\n"))

    offenders =
      state.skeleton
      |> String.split("\n")
      |> Enum.reject(&(&1 == marker or &1 == ""))
      |> Enum.reject(&MapSet.member?(source_lines, &1))

    assert offenders == [],
           "these emitted lines are NOT verbatim from the source: #{inspect(offenders)}"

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
end
