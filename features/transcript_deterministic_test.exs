defmodule AsyncTokenPrepper.Features.TranscriptDeterministicTest do
  use Cabbage.Feature, async: true, file: "transcript_deterministic.feature"

  alias AsyncTokenPrepper.Transcript.{Parser, Deterministic}

  @fixtures Path.expand("../test/support/fixtures", __DIR__)

  defgiven ~r/^the transcript fixture "(?<name>[^"]+)" is parsed$/, %{name: name}, state do
    lines = Parser.parse_file(Path.join(@fixtures, name))
    {:ok, Map.put(state, :lines, lines)}
  end

  defwhen ~r/^facts are extracted$/, _matches, state do
    {:ok, Map.put(state, :facts, Deterministic.extract(state.lines))}
  end

  defthen ~r/^only user, assistant and system lines are kept$/, _matches, state do
    types = state.lines |> Enum.map(& &1["type"]) |> Enum.uniq() |> Enum.sort()
    assert types == ["assistant", "system", "user"]
    {:ok, state}
  end

  defthen ~r/^the tool "(?<tool>[^"]+)" was called (?<n>\d+) times$/, %{tool: tool, n: n}, state do
    assert Map.get(state.facts.tool_calls, tool, 0) == String.to_integer(n)
    {:ok, state}
  end

  defthen ~r/^the modified files include "(?<path>[^"]+)"$/, %{path: path}, state do
    assert path in state.facts.files_modified
    {:ok, state}
  end

  defthen ~r/^the created files include "(?<path>[^"]+)"$/, %{path: path}, state do
    assert path in state.facts.files_created
    {:ok, state}
  end

  defthen ~r/^the read files do not include "(?<path>[^"]+)"$/, %{path: path}, state do
    refute path in state.facts.files_read
    {:ok, state}
  end

  defthen ~r/^the total input tokens are (?<n>\d+)$/, %{n: n}, state do
    assert state.facts.input_tokens == String.to_integer(n)
    {:ok, state}
  end

  defthen ~r/^the total output tokens are (?<n>\d+)$/, %{n: n}, state do
    assert state.facts.output_tokens == String.to_integer(n)
    {:ok, state}
  end

  defthen ~r/^there is (?<n>\d+) error$/, %{n: n}, state do
    assert length(state.facts.errors) == String.to_integer(n)
    {:ok, state}
  end

  defthen ~r/^the error is marked resolved$/, _matches, state do
    assert Enum.all?(state.facts.errors, & &1.resolved)
    {:ok, state}
  end

  defthen ~r/^a user prompt mentions "(?<needle>[^"]+)"$/, %{needle: needle}, state do
    assert Enum.any?(state.facts.user_prompts, &String.contains?(&1, needle))
    {:ok, state}
  end
end
