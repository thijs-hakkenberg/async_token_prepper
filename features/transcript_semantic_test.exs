defmodule AsyncTokenPrepper.Features.TranscriptSemanticTest do
  use Cabbage.Feature, async: false, file: "transcript_semantic.feature"

  import Mox

  alias AsyncTokenPrepper.LLM.{Completion, ProviderMock}
  alias AsyncTokenPrepper.Transcript.{Facts, Semantic, Report}

  setup :set_mox_from_context
  setup :verify_on_exit!

  defgiven ~r/^deterministic facts for a session$/, _matches, state do
    facts = %Facts{
      input_tokens: 960,
      output_tokens: 165,
      tool_calls: %{"Bash" => 2, "Edit" => 1},
      files_modified: ["lib/parser.ex"],
      errors: [%{message: "boom", resolved: true}]
    }

    {:ok, Map.put(state, :facts, facts)}
  end

  defgiven ~r/^the model returns a valid JSON summary$/, _matches, state do
    json = ~s({"session_intent":"Add validation","current_state":"tests pass","pending_tasks":["docs"],"decisions":[{"decision":"guard clause","rationale":"reject non-binaries"}]})

    stub_chat(%Completion{
      content: json,
      model: "test",
      prompt_tokens: 50,
      completion_tokens: 40,
      truncated?: false
    })

    {:ok, state}
  end

  defgiven ~r/^the model returns a truncated response$/, _matches, state do
    stub_chat(%Completion{
      content: ~s({"session_intent":"Add valid),
      model: "test",
      prompt_tokens: 50,
      completion_tokens: 1024,
      truncated?: true
    })

    {:ok, state}
  end

  defgiven ~r/^the model returns a zero-token completion$/, _matches, state do
    stub_chat(%Completion{
      content: "",
      model: "test",
      prompt_tokens: 0,
      completion_tokens: 0,
      truncated?: false
    })

    {:ok, state}
  end

  defgiven ~r/^the model returns prose that is not JSON$/, _matches, state do
    stub_chat(%Completion{
      content: "Sure! Here is a friendly summary of the session with no JSON at all.",
      model: "test",
      prompt_tokens: 50,
      completion_tokens: 30,
      truncated?: false
    })

    {:ok, state}
  end

  defwhen ~r/^the semantic pass runs$/, _matches, state do
    result = Semantic.summarize(state.facts, "reduced context", provider: ProviderMock)
    {:ok, Map.put(state, :result, result)}
  end

  defthen ~r/^a summary is produced$/, _matches, state do
    assert {:ok, _summary} = state.result
    {:ok, state}
  end

  defthen ~r/^the semantic pass is skipped$/, _matches, state do
    assert state.result == :skip
    {:ok, state}
  end

  defthen ~r/^the rendered report contains the ground truth section$/, _matches, state do
    {:ok, summary} = state.result
    report = Report.render(state.facts, summary)
    assert String.contains?(report, "## Ground truth")
    {:ok, Map.put(state, :report, report)}
  end

  defthen ~r/^the rendered report contains the advisory section$/, _matches, state do
    assert String.contains?(state.report, "## Advisory summary (LLM-generated")
    {:ok, state}
  end

  defthen ~r/^the rendered report has no advisory section$/, _matches, state do
    report = Report.render(state.facts, nil)
    refute String.contains?(report, "## Advisory summary")
    {:ok, state}
  end

  defp stub_chat(completion) do
    expect(ProviderMock, :chat, fn _messages, _opts -> {:ok, completion} end)
  end
end
