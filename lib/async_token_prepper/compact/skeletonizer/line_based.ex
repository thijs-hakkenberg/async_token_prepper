defmodule AsyncTokenPrepper.Compact.Skeletonizer.LineBased do
  @moduledoc """
  Copy-only, grammar-free skeletonizer for languages we cannot AST-parse in the
  MVP (TypeScript/JavaScript first).

  We have no tree-sitter, so we do not pretend to parse a grammar. Instead we
  extract *declaration lines* by anchored line patterns and elide the bodies
  between matched braces. The faithfulness contract is enforced structurally:

    * Every emitted line other than the elision marker is a **verbatim** line
      from the source — we only ever copy or drop whole lines, never rewrite one.
    * When we cannot confidently locate the end of a construct, we keep the
      lines rather than guess.

  Fidelity is always `:heuristic`: what is shown is real, but some real
  declarations may be omitted. Callers that need completeness fall back to the
  raw file (recorded as `:raw_fallback` upstream).

  The elision marker is a language-appropriate comment so the skeleton stays
  visually coherent; it is the only non-verbatim line and is excluded from the
  verbatim invariant by callers via `elision_marker/1`.
  """

  @behaviour AsyncTokenPrepper.Compact.Skeletonizer

  @marker "  // ..."

  # Container declarations: their `{ ... }` holds member declarations, not an
  # executable body, so we recurse INTO them (keeping member signature lines)
  # rather than eliding the whole thing.
  @container_patterns [
    ~r/^export\s+(?:default\s+)?(?:abstract\s+class|class|interface|enum|namespace)\b/,
    ~r/^export\s+(?:declare\s+)?(?:module|namespace)\b/,
    ~r/^(?:declare\s+)?(?:abstract\s+)?class\b/,
    ~r/^interface\b/,
    ~r/^enum\b/,
    ~r/^namespace\b/,
    ~r/^module\b/
  ]

  # Anchored patterns that identify a "keep this line" declaration. Matched
  # against the trimmed line. Order does not matter; any match keeps the line.
  @keep_patterns @container_patterns ++
                   [
                     # imports / exports of bindings
                     ~r/^import\b/,
                     ~r/^export\s+(?:default\s+)?(?:type|const|let|var|function|async\s+function)\b/,
                     ~r/^export\s*\{/,
                     ~r/^export\s+\*/,
                     ~r/^export\s+default\b/,
                     # top-level & member declarations
                     ~r/^type\s+\w/,
                     ~r/^(?:async\s+)?function\b/,
                     ~r/^(?:public|private|protected|readonly|static|abstract|get|set|async)\b/,
                     ~r/^constructor\b/,
                     # bare member method / property signatures inside a container,
                     # e.g. `run(): void {` or `id: string;`
                     ~r/^\w[\w$]*\s*[(:<]/,
                     # decorators
                     ~r/^@\w/
                   ]

  @doc "The elision marker line emitted in place of a body."
  @spec elision_marker(atom()) :: String.t()
  def elision_marker(_lang), do: @marker

  @impl true
  def skeletonize(source, _opts \\ []) when is_binary(source) do
    lines = String.split(source, "\n")
    kept = extract(lines)
    {:ok, Enum.join(kept, "\n"), :heuristic}
  end

  # Walk lines top to bottom. When a line matches a keep pattern, emit it
  # verbatim. If that construct opens a brace body on the same line, emit a
  # single marker and skip lines until the matching close brace (tracked by
  # net brace depth), then emit that closing line verbatim too.
  defp extract(lines) do
    do_extract(lines, [], :scan)
    |> Enum.reverse()
  end

  defp do_extract([], acc, _mode), do: acc

  defp do_extract([line | rest], acc, :scan) do
    trimmed = String.trim_leading(line)

    cond do
      trimmed == "" ->
        do_extract(rest, acc, :scan)

      # A closing brace surfacing in scan mode belongs to a container we kept
      # (callable bodies consume their own closer in skip_body). Keep it verbatim
      # so the container stays balanced in the skeleton.
      String.starts_with?(trimmed, "}") ->
        do_extract(rest, [line | acc], :scan)

      container?(trimmed) and brace_delta(line) > 0 ->
        # Recurse into the container: keep the opener, keep scanning its members.
        do_extract(rest, [line | acc], :scan)

      keep?(trimmed) ->
        depth = brace_delta(line)

        if depth > 0 do
          # Callable body opens on this line; keep the signature, elide the body.
          acc = [@marker, line | acc]
          skip_body(rest, acc, depth)
        else
          do_extract(rest, [line | acc], :scan)
        end

      true ->
        # Not a recognised declaration: drop it (safe — omission, not fabrication).
        do_extract(rest, acc, :scan)
    end
  end

  # Skip lines until brace depth returns to zero, then emit the closing line
  # verbatim so the construct is syntactically balanced in the skeleton.
  defp skip_body([], acc, _depth), do: acc

  defp skip_body([line | rest], acc, depth) do
    new_depth = depth + brace_delta(line)

    if new_depth <= 0 do
      do_extract(rest, [line | acc], :scan)
    else
      skip_body(rest, acc, new_depth)
    end
  end

  defp keep?(trimmed), do: Enum.any?(@keep_patterns, &Regex.match?(&1, trimmed))

  defp container?(trimmed), do: Enum.any?(@container_patterns, &Regex.match?(&1, trimmed))

  # Net brace balance for a line: (# of "{") - (# of "}"). Good enough for the
  # common cases; braces inside strings/comments are a known imprecision that we
  # accept in exchange for never rewriting a line (worst case: over- or
  # under-eliding a body, never a fabricated signature).
  defp brace_delta(line) do
    opens = count_char(line, ?{)
    closes = count_char(line, ?})
    opens - closes
  end

  defp count_char(line, char) do
    line |> String.to_charlist() |> Enum.count(&(&1 == char))
  end
end
