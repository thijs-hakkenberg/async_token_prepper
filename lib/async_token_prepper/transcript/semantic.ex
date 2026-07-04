defmodule AsyncTokenPrepper.Transcript.Semantic do
  @moduledoc """
  Advisory semantic pass: asks a local LLM for a high-level session summary,
  then parses and validates it. Everything here is best-effort and gated:

    * Any provider error, empty completion, or truncated output → `:skip`.
    * Content is parsed with the populated-result-first, fall-through-to-JSON
      strategy (local GGUF models rarely emit clean tool-calls), then validated
      via `Summary.validate/1`. A validation failure → `:skip`.

  A `:skip` means the digest is emitted with the deterministic facts alone — we
  never render a fabricated or half-formed advisory section.
  """

  alias AsyncTokenPrepper.LLM.Completion
  alias AsyncTokenPrepper.Transcript.{Facts, Summary}

  @provider Application.compile_env(
              :async_token_prepper,
              :llm_provider_impl,
              AsyncTokenPrepper.LLM.Client
            )

  @doc """
  Produce an advisory `Summary` from the deterministic facts and a reduced
  transcript context, or `:skip` if anything is off.
  """
  @spec summarize(Facts.t(), String.t(), keyword()) :: {:ok, Summary.t()} | :skip
  def summarize(%Facts{} = facts, reduced_context, opts \\ []) do
    provider = Keyword.get(opts, :provider, @provider)
    messages = build_messages(facts, reduced_context)

    with {:ok, %Completion{} = c} <- provider.chat(messages, opts),
         :ok <- guard_completion(c),
         {:ok, json} <- parse_content(c.content),
         {:ok, summary} <- Summary.validate(json) do
      {:ok, summary}
    else
      _ -> :skip
    end
  end

  # A completion with zero total tokens means the model never ran; a truncated
  # one means the JSON is incomplete. Both are unusable for advice.
  defp guard_completion(%Completion{truncated?: true}), do: :error

  defp guard_completion(%Completion{} = c) do
    if Completion.total_tokens(c) == 0, do: :error, else: :ok
  end

  # Populated-result-first: try the whole content as JSON, then a fenced ```json
  # block, then any brace-delimited object. Anything else → error (→ :skip).
  defp parse_content(content) when is_binary(content) do
    content
    |> candidates()
    |> Enum.find_value(:error, fn candidate ->
      case Jason.decode(candidate) do
        {:ok, map} when is_map(map) -> {:ok, map}
        _ -> nil
      end
    end)
  end

  defp candidates(content) do
    trimmed = String.trim(content)

    fenced =
      case Regex.run(~r/```(?:json)?\s*(\{.*\})\s*```/s, content) do
        [_, json] -> [json]
        _ -> []
      end

    braced =
      case Regex.run(~r/\{.*\}/s, content) do
        [json] -> [json]
        _ -> []
      end

    [trimmed] ++ fenced ++ braced
  end

  defp build_messages(%Facts{} = facts, reduced_context) do
    system = """
    You summarise a coding session. Return ONLY a JSON object with keys:
    session_intent (string), current_state (string), pending_tasks (array of
    strings), decisions (array of {decision, rationale}). Do not invent files or
    facts; base the summary only on the provided context.
    """

    user = """
    Deterministic facts:
    - tools used: #{inspect(facts.tool_calls)}
    - files modified: #{inspect(facts.files_modified)}
    - files created: #{inspect(facts.files_created)}
    - open errors: #{Enum.count(facts.errors, &(not &1.resolved))}

    Reduced conversation:
    #{reduced_context}
    """

    [
      %{role: "system", content: system},
      %{role: "user", content: user}
    ]
  end
end
