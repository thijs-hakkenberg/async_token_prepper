defmodule AsyncTokenPrepper.Transcript.Parser do
  @moduledoc """
  Streaming JSONL parser for Claude Code transcripts.

  Decodes one object per line and tolerates garbage lines (blank or invalid
  JSON) by skipping them — a transcript is appended to live, so a truncated
  final line must never crash the extractor. UI-noise line types that carry no
  extractable facts are dropped here so downstream code only sees the types it
  depends on.
  """

  # Line types that carry facts we extract; everything else is UI noise.
  @kept_types ~w(user assistant system)

  @doc """
  Parse a JSONL file into a list of decoded maps (kept types only).
  Invalid or blank lines are skipped.
  """
  @spec parse_file(String.t()) :: [map()]
  def parse_file(path) do
    path
    |> File.stream!()
    |> parse_stream()
  end

  @doc "Parse an enumerable of raw lines (or a binary blob) into kept maps."
  @spec parse_stream(Enumerable.t() | String.t()) :: [map()]
  def parse_stream(blob) when is_binary(blob) do
    blob |> String.split("\n") |> parse_stream()
  end

  def parse_stream(lines) do
    lines
    |> Stream.map(&decode_line/1)
    |> Stream.reject(&is_nil/1)
    |> Stream.filter(&kept?/1)
    |> Enum.to_list()
  end

  defp decode_line(line) do
    case line |> String.trim() |> decode_nonempty() do
      {:ok, map} when is_map(map) -> map
      _ -> nil
    end
  end

  defp decode_nonempty(""), do: :skip
  defp decode_nonempty(str), do: Jason.decode(str)

  defp kept?(%{"type" => t}), do: t in @kept_types
  defp kept?(_), do: false
end
