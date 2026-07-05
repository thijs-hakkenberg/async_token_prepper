defmodule AsyncTokenPrepper.Transcript.Digest do
  @moduledoc """
  Compacts one Claude Code transcript file into a digest: the deterministic
  ground-truth facts always, plus a gated advisory summary when the profile and
  model health allow.

  This is the piece that wires the (previously isolated) transcript modules into
  a runnable flow. The deterministic report is emitted regardless; the semantic
  pass is skipped (leaving facts-only) on any model trouble.
  """

  alias AsyncTokenPrepper.Transcript.{Parser, Deterministic, Semantic, Report, Facts}

  @doc """
  Build `{session_id, markdown}` for a transcript file.

    * `opts[:advisory]` — when true and health allows, attempt the Semantic pass.
    * `opts[:provider]` — LLM provider (injectable for tests).
  """
  @spec compact(String.t(), keyword()) :: {String.t(), String.t()}
  def compact(path, opts \\ []) do
    session_id = Path.basename(path, ".jsonl")
    lines = Parser.parse_file(path)
    facts = Deterministic.extract(lines)

    summary =
      if Keyword.get(opts, :advisory, false) do
        case Semantic.summarize(facts, reduced_context(lines), opts) do
          {:ok, s} -> s
          :skip -> nil
        end
      end

    {session_id, Report.render(facts, summary)}
  end

  @doc "Just the deterministic facts for a transcript (no LLM)."
  @spec facts(String.t()) :: Facts.t()
  def facts(path) do
    path |> Parser.parse_file() |> Deterministic.extract()
  end

  # A compact textual context for the semantic pass: user prompts plus assistant
  # text blocks, excluding raw tool output (which is huge and low-signal).
  defp reduced_context(lines) do
    lines
    |> Enum.flat_map(&text_of/1)
    |> Enum.join("\n")
    |> String.slice(0, 6_000)
  end

  defp text_of(%{"type" => "user", "message" => %{"content" => c}}) when is_binary(c),
    do: ["USER: " <> c]

  defp text_of(%{"type" => "assistant", "message" => %{"content" => content}})
       when is_list(content) do
    for %{"type" => "text", "text" => t} <- content, is_binary(t), do: "ASSISTANT: " <> t
  end

  defp text_of(_), do: []
end
