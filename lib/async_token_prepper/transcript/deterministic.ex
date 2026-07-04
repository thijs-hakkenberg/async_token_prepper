defmodule AsyncTokenPrepper.Transcript.Deterministic do
  @moduledoc """
  Deterministic (no-LLM) extractor that turns parsed transcript lines into a
  `Facts` struct — the ground truth for a conversation digest.

  Ported from the opencode hybrid-compaction pipeline's deterministic phase:

    * Files are categorised from `tool_use` inputs — Read → read, Edit → modified,
      Write → created — and a file that was modified or created is removed from
      the read set (it is no longer "just read").
    * Errors are detected from tool results (non-empty `stderr`, `interrupted`)
      and marked resolved when a later successful tool result appears (a
      deterministic, reproducible heuristic).
    * Token counts are SUMMED from the real `message.usage` fields — exact
      accounting, not an estimate.
  """

  alias AsyncTokenPrepper.Transcript.Facts

  @read_tools ~w(read view)
  @modify_tools ~w(edit str_replace patch multiedit)
  @create_tools ~w(write create)

  @error_re ~r/(?:error|exception|failed|failure|traceback)/i
  @resolution_re ~r/(?:0 failures|all tests passed|passed|success|fixed|resolved)/i

  @doc "Build ground-truth `Facts` from parsed transcript lines."
  @spec extract([map()]) :: Facts.t()
  def extract(lines) do
    {reads, mods, creates} = extract_files(lines)

    %Facts{
      files_read: reads |> MapSet.difference(MapSet.union(mods, creates)) |> sorted(),
      files_modified: sorted(mods),
      files_created: sorted(creates),
      tool_calls: tool_histogram(lines),
      errors: extract_errors(lines),
      user_prompts: user_prompts(lines)
    }
    |> add_token_usage(lines)
  end

  # --- files ---

  defp extract_files(lines) do
    Enum.reduce(lines, {MapSet.new(), MapSet.new(), MapSet.new()}, fn line, acc ->
      line
      |> tool_uses()
      |> Enum.reduce(acc, fn tu, {r, m, c} ->
        name = String.downcase(tu["name"] || "")
        path = get_in(tu, ["input", "file_path"]) || get_in(tu, ["input", "path"])

        cond do
          is_nil(path) -> {r, m, c}
          name in @read_tools -> {MapSet.put(r, path), m, c}
          name in @modify_tools -> {r, MapSet.put(m, path), c}
          name in @create_tools -> {r, m, MapSet.put(c, path)}
          true -> {r, m, c}
        end
      end)
    end)
  end

  # --- tool histogram ---

  defp tool_histogram(lines) do
    lines
    |> Enum.flat_map(&tool_uses/1)
    |> Enum.frequencies_by(& &1["name"])
  end

  # --- errors with resolution status ---

  defp extract_errors(lines) do
    # An error found at index i is "resolved" if any later line carries a
    # success signal in a tool result.
    indexed = Enum.with_index(lines)

    for {line, i} <- indexed, msg = error_message(line), not is_nil(msg) do
      resolved? =
        indexed
        |> Enum.drop(i + 1)
        |> Enum.any?(fn {later, _} -> success_signal?(later) end)

      %{message: msg, resolved: resolved?}
    end
  end

  defp error_message(%{"toolUseResult" => %{} = tur}) do
    stderr = tur["stderr"] || ""
    interrupted = tur["interrupted"] == true

    cond do
      interrupted -> "interrupted"
      stderr != "" and Regex.match?(@error_re, stderr) -> String.trim(stderr)
      true -> nil
    end
  end

  defp error_message(_), do: nil

  defp success_signal?(%{"toolUseResult" => %{} = tur}) do
    stdout = tur["stdout"] || ""
    Regex.match?(@resolution_re, stdout)
  end

  defp success_signal?(_), do: false

  # --- token usage (exact, summed from message.usage) ---

  defp add_token_usage(facts, lines) do
    Enum.reduce(lines, facts, fn line, acc ->
      case usage(line) do
        nil ->
          acc

        u ->
          %{
            acc
            | input_tokens: acc.input_tokens + int(u["input_tokens"]),
              output_tokens: acc.output_tokens + int(u["output_tokens"]),
              cache_read_tokens: acc.cache_read_tokens + int(u["cache_read_input_tokens"]),
              cache_creation_tokens:
                acc.cache_creation_tokens + int(u["cache_creation_input_tokens"])
          }
      end
    end)
  end

  defp usage(%{"type" => "assistant", "message" => %{"usage" => u}}) when is_map(u), do: u
  defp usage(_), do: nil

  # --- user prompts ---

  defp user_prompts(lines) do
    for %{"type" => "user", "promptSource" => "user", "message" => %{"content" => c}} <- lines,
        is_binary(c) do
      c
    end
  end

  # --- helpers ---

  defp tool_uses(%{"type" => "assistant", "message" => %{"content" => content}})
       when is_list(content) do
    for %{"type" => "tool_use"} = tu <- content, do: tu
  end

  defp tool_uses(_), do: []

  defp sorted(set), do: set |> MapSet.to_list() |> Enum.sort()

  defp int(nil), do: 0
  defp int(n) when is_integer(n), do: n
  defp int(_), do: 0
end
