defmodule AsyncTokenPrepper.Features.ElixirSkeletonizerTest do
  use Cabbage.Feature, async: true, file: "elixir_skeletonizer.feature"

  alias AsyncTokenPrepper.Compact.Skeletonizer.Elixir, as: Skel

  defgiven ~r/^the Elixir source:$/, %{doc_string: source}, state do
    {:ok, Map.put(state, :source, source)}
  end

  defwhen ~r/^it is skeletonized as elixir$/, _matches, state do
    {:ok, skeleton, fidelity} = Skel.skeletonize(state.source)
    {:ok, state |> Map.put(:skeleton, IO.iodata_to_binary(skeleton)) |> Map.put(:fidelity, fidelity)}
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

  defthen ~r/^the skeleton re-parses as valid elixir$/, _matches, state do
    assert {:ok, _ast} = Code.string_to_quoted(state.skeleton),
           "skeleton did not re-parse:\n#{state.skeleton}"

    {:ok, state}
  end
end
