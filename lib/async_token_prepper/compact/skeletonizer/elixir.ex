defmodule AsyncTokenPrepper.Compact.Skeletonizer.Elixir do
  @moduledoc """
  AST-exact skeletonizer for Elixir source.

  Strategy — parse with `Code.string_to_quoted/2` (carrying line/column and token
  metadata), then emit **verbatim source slices** for the constructs worth
  keeping, replacing function bodies with a uniform `# ...` elision marker.

  We deliberately do not use `Macro.to_string/1` to render heads: it reformats
  (e.g. rewriting keyword-form `def f, do: x` into block form, or adding parens
  to `@spec`). Slicing the original source keeps the skeleton byte-faithful to
  what the developer wrote, and the result re-parses as valid Elixir.

  Fidelity is `:exact` on a successful parse; unparseable source degrades to
  `:raw_fallback` (the source is returned unchanged) rather than guessing.
  """

  @behaviour AsyncTokenPrepper.Compact.Skeletonizer

  # Definition macros whose bodies we elide.
  @defs [:def, :defp, :defmacro, :defmacrop]

  @impl true
  def skeletonize(source, _opts \\ []) when is_binary(source) do
    case Code.string_to_quoted(source, columns: true, token_metadata: true) do
      {:ok, ast} ->
        lines = String.split(source, "\n")
        elide_ranges = collect_def_bodies(ast)
        skeleton = render(lines, elide_ranges)
        {:ok, skeleton, :exact}

      {:error, _} ->
        {:ok, source, :raw_fallback}
    end
  end

  # Walk the AST collecting, for each def-like node, the source range of its body
  # to elide: {do_line, do_col, end_line} for block form, or {:inline, line} for
  # keyword form (`, do:` on a single logical line).
  defp collect_def_bodies(ast) do
    {_ast, ranges} =
      Macro.prewalk(ast, [], fn
        {op, meta, args} = node, acc when op in @defs and is_list(args) ->
          {node, add_body_range(meta, acc)}

        node, acc ->
          {node, acc}
      end)

    ranges
  end

  defp add_body_range(meta, acc) do
    cond do
      # Block form: `do ... end`. Elide the lines strictly inside the do/end.
      Keyword.has_key?(meta, :do) and Keyword.has_key?(meta, :end) ->
        do_line = meta[:do][:line]
        do_col = meta[:do][:column]
        end_line = meta[:end][:line]
        [{:block, do_line, do_col, end_line} | acc]

      # Keyword form: `def f(...), do: expr` — collapse the whole logical span
      # onto its head. We record the start line; rendering trims at `, do:`.
      true ->
        start_line = meta[:line]
        end_line = get_in(meta, [:end_of_expression, :line]) || start_line
        [{:inline, start_line, end_line} | acc]
    end
  end

  defp render(lines, ranges) do
    block_elides = for {:block, dl, dc, el} <- ranges, into: %{}, do: {dl, {dc, el}}
    inline_elides = for {:inline, sl, el} <- ranges, into: %{}, do: {sl, el}

    # Lines from just after the `do` through the real `end` (inclusive) are
    # dropped; the block form re-emits a synthetic `# ...` + `end` at the do_line,
    # so keeping the original `end` too would double it.
    dropped =
      Enum.reduce(block_elides, MapSet.new(), fn {dl, {_dc, el}}, acc ->
        Enum.reduce((dl + 1)..el//1, acc, &MapSet.put(&2, &1))
      end)

    lines
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {text, idx} ->
      cond do
        MapSet.member?(dropped, idx) ->
          []

        Map.has_key?(block_elides, idx) ->
          {do_col, _el} = block_elides[idx]
          # Keep the head verbatim up to and including `do`, then elide.
          head = String.slice(text, 0, do_col - 1) <> "do"
          indent = leading_ws(text)
          [head, indent <> "  # ...", indent <> "end"]

        Map.has_key?(inline_elides, idx) ->
          # Keep the signature verbatim up to `, do:`, drop the inline body.
          [trim_inline_body(text)]

        true ->
          [text]
      end
    end)
    |> Enum.join("\n")
  end

  defp leading_ws(line) do
    case Regex.run(~r/^\s*/, line) do
      [ws] -> ws
      _ -> ""
    end
  end

  # `def f(x), do: body` -> `def f(x)`. Faithful: keeps the verbatim signature,
  # drops only the body expression. If no `, do:` is present, keep the line.
  defp trim_inline_body(line) do
    case Regex.run(~r/^(.*?),\s*do:\s/, line, return: :index) do
      [{0, len} | _] -> String.slice(line, 0, cut_before_comma(line, len))
      _ -> line
    end
  end

  defp cut_before_comma(line, matched_len) do
    # matched_len covers up to and including ", do: "; back up to the comma.
    prefix = String.slice(line, 0, matched_len)

    case Regex.run(~r/,\s*do:\s$/, prefix, return: :index) do
      [{comma_at, _} | _] -> comma_at
      _ -> matched_len
    end
  end
end
