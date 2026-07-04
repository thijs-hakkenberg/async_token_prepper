defmodule AsyncTokenPrepper.Compact.DocReducer do
  @moduledoc """
  Deterministic prose reducer for Markdown / plain text.

  Keeps the document outline (heading lines) and the *lede* — the first sentence
  — of each section, dropping the rest. All retained text is verbatim from the
  source; the reducer only selects and drops, it never rewrites. This is the
  ground-truth prose view; an optional LLM advisory summary may be appended
  upstream under the `:faithful_plus_advisory` profile, clearly labelled.
  """

  @heading ~r/^\s{0,3}\#{1,6}\s/

  @doc "Reduce prose to headings + first sentence per section."
  @spec reduce(String.t()) :: String.t()
  def reduce(source) when is_binary(source) do
    source
    |> split_blocks()
    |> Enum.flat_map(&reduce_block/1)
    |> Enum.join("\n\n")
  end

  # Split into blocks on blank lines, preserving each block's text.
  defp split_blocks(source) do
    source
    |> String.split(~r/\n[ \t]*\n/, trim: true)
    |> Enum.map(&String.trim_trailing/1)
  end

  defp reduce_block(block) do
    cond do
      heading?(block) -> [block]
      lede(block) == "" -> []
      true -> [lede(block)]
    end
  end

  defp heading?(block) do
    block
    |> String.split("\n", parts: 2)
    |> hd()
    |> then(&Regex.match?(@heading, &1))
  end

  # First sentence of a block, verbatim: everything up to and including the
  # first sentence terminator (. ! ?) followed by whitespace or end-of-block.
  defp lede(block) do
    text = block |> String.replace("\n", " ") |> String.trim()

    case Regex.run(~r/^.*?[.!?](?=\s|$)/s, text) do
      [sentence] -> String.trim(sentence)
      _ -> text
    end
  end
end
