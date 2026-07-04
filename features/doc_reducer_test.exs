defmodule AsyncTokenPrepper.Features.DocReducerTest do
  use Cabbage.Feature, async: true, file: "doc_reducer.feature"

  alias AsyncTokenPrepper.Compact.DocReducer

  @fixtures Path.expand("../test/support/fixtures", __DIR__)

  defgiven ~r/^the Markdown fixture "(?<name>[^"]+)"$/, %{name: name}, state do
    {:ok, Map.put(state, :source, File.read!(Path.join(@fixtures, name)))}
  end

  defwhen ~r/^it is reduced as markdown$/, _matches, state do
    {:ok, Map.put(state, :reduction, DocReducer.reduce(state.source))}
  end

  defthen ~r/^the reduction contains "(?<needle>[^"]+)"$/, %{needle: needle}, state do
    assert String.contains?(state.reduction, needle),
           "expected reduction to contain #{inspect(needle)}\n--- reduction ---\n#{state.reduction}"

    {:ok, state}
  end

  defthen ~r/^the reduction does not contain "(?<needle>[^"]+)"$/, %{needle: needle}, state do
    refute String.contains?(state.reduction, needle),
           "expected reduction NOT to contain #{inspect(needle)}\n--- reduction ---\n#{state.reduction}"

    {:ok, state}
  end

  defthen ~r/^the reduction is no longer than the source$/, _matches, state do
    assert String.length(state.reduction) <= String.length(state.source)
    {:ok, state}
  end
end
