defmodule AsyncTokenPrepper.Compact.Skeletonizer.TreeSitter do
  @moduledoc """
  Grammar-accurate TypeScript/TSX skeletonizer backed by the tree-sitter NIF.

  It asks the NIF for byte-range spans of signature nodes, then slices the
  ORIGINAL source at those ranges — so every emitted signature is a verbatim
  substring, the same copy-only faithfulness the regex `LineBased` extractor
  has, but grammar-accurate: multiline generics, arrow-function consts,
  overloads, nested members, and braces inside strings/comments are all handled.

  Fidelity is `:exact` on a clean parse (tree-sitter's spans are grammar-true).
  If the NIF is unavailable (crate not built) or the parse fails, it falls back
  to `LineBased` and its `:heuristic` fidelity — the harness never loses TS
  coverage just because the native build is missing.
  """

  @behaviour AsyncTokenPrepper.Compact.Skeletonizer

  alias AsyncTokenPrepper.Native.TreeSitter
  alias AsyncTokenPrepper.Compact.Skeletonizer.LineBased

  @indent "  "
  @marker "// ..."

  @impl true
  def skeletonize(source, opts \\ []) when is_binary(source) do
    tsx? = Keyword.get(opts, :tsx, false)

    case safe_extract(source, tsx?) do
      {:ok, spans} ->
        {:ok, render(source, spans), :exact}

      _ ->
        # NIF missing or parse failed — degrade to the regex extractor rather
        # than lose coverage or fabricate.
        LineBased.skeletonize(source, opts)
    end
  end

  # The NIF raises if the crate wasn't compiled; treat that as "unavailable".
  defp safe_extract(source, tsx?) do
    TreeSitter.extract_spans(source, tsx?)
  rescue
    ErlangError -> {:error, :nif_not_loaded}
  end

  # Render spans (emitted pre-order by the walk, each tagged with a nesting
  # `depth`) into a nested skeleton. A container header is any span whose slice
  # ends in `{`; it opens a level that the following deeper-depth spans populate,
  # and is closed with a matching `}` when depth drops back.
  defp render(source, spans) do
    {lines, open} =
      Enum.reduce(spans, {[], []}, fn {sb, eb, depth, has_body}, {acc, open} ->
        # Close any containers deeper than or equal to this span's depth.
        {acc, open} = close_to(acc, open, depth)

        indent = String.duplicate(@indent, depth)
        slice = source |> binary_part(sb, eb - sb) |> String.trim_trailing()
        rendered = reindent(slice, indent)

        cond do
          String.ends_with?(slice, "{") ->
            # Container header — record its depth so we can close it later.
            {[rendered | acc], [depth | open]}

          has_body ->
            body =
              " {\n" <> indent <> @indent <> @marker <> "\n" <> indent <> "}"

            {[rendered <> body | acc], open}

          true ->
            {[rendered | acc], open}
        end
      end)

    {lines, _} = close_to(lines, open, 0)
    lines |> Enum.reverse() |> Enum.join("\n")
  end

  # Emit closing braces for every open container at depth >= `depth`.
  defp close_to(acc, open, depth) do
    {to_close, remaining} = Enum.split_while(open, &(&1 >= depth))

    acc =
      Enum.reduce(to_close, acc, fn d, a ->
        [String.duplicate(@indent, d) <> "}" | a]
      end)

    {acc, remaining}
  end

  # Re-indent a (possibly multiline) verbatim slice: set the first line to the
  # target indent and shift every continuation line by the same delta, preserving
  # the slice's own relative indentation. Tokens are untouched (verbatim).
  defp reindent(slice, indent) do
    [first | rest] = String.split(slice, "\n")
    first_out = indent <> String.trim_leading(first)
    base = leading_ws_len(first)

    rest_out =
      Enum.map(rest, fn
        "" ->
          ""

        line ->
          keep = max(leading_ws_len(line) - base, 0)
          indent <> String.duplicate(" ", keep) <> String.trim_leading(line)
      end)

    Enum.join([first_out | rest_out], "\n")
  end

  defp leading_ws_len(line) do
    line |> String.graphemes() |> Enum.take_while(&(&1 == " " or &1 == "\t")) |> length()
  end
end
