defmodule AsyncTokenPrepper.Features.AdvisorTest do
  use Cabbage.Feature, async: false, file: "advisor.feature"

  import Mox

  alias AsyncTokenPrepper.Advisor
  alias AsyncTokenPrepper.LLM.{Completion, ProviderMock}

  setup :set_mox_from_context
  setup :verify_on_exit!

  defp stub_chat(completion) do
    stub(ProviderMock, :chat, fn _messages, _opts -> {:ok, completion} end)
  end

  defgiven ~r/^the model returns advisory prose "(?<prose>[^"]+)"$/, %{prose: prose}, state do
    stub_chat(%Completion{content: prose, model: "t", prompt_tokens: 20, completion_tokens: 10, truncated?: false})
    {:ok, state}
  end

  defgiven ~r/^the model returns a zero-token completion$/, _m, state do
    stub_chat(%Completion{content: "", model: "t", prompt_tokens: 0, completion_tokens: 0, truncated?: false})
    {:ok, state}
  end

  defgiven ~r/^the model returns a truncated completion$/, _m, state do
    stub_chat(%Completion{content: "Handles", model: "t", prompt_tokens: 20, completion_tokens: 512, truncated?: true})
    {:ok, state}
  end

  defgiven ~r/^the model returns empty content$/, _m, state do
    stub_chat(%Completion{content: "   ", model: "t", prompt_tokens: 20, completion_tokens: 5, truncated?: false})
    {:ok, state}
  end

  defwhen ~r/^an advisory summary is requested for a (?<kind>\w+)$/, %{kind: kind}, state do
    result = Advisor.summarize("some source text", String.to_existing_atom(kind), provider: ProviderMock)
    {:ok, Map.put(state, :result, result)}
  end

  defthen ~r/^advisory prose is produced$/, _m, state do
    assert {:ok, _} = state.result
    {:ok, state}
  end

  defthen ~r/^the advisory prose is "(?<prose>[^"]+)"$/, %{prose: prose}, state do
    assert {:ok, ^prose} = state.result
    {:ok, state}
  end

  defthen ~r/^the advisory is skipped$/, _m, state do
    assert state.result == :skip
    {:ok, state}
  end
end
