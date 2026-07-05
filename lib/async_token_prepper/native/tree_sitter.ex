defmodule AsyncTokenPrepper.Native.TreeSitter do
  @moduledoc """
  Rustler NIF wrapping tree-sitter for grammar-accurate TypeScript/TSX parsing.

  `extract_spans/2` returns byte-range spans of signature-worthy nodes; the
  caller slices the original source at those ranges, so extraction stays
  copy-only (verbatim) — tree-sitter tells us *where* to cut, never *what* to
  write. This is the grammar-accurate upgrade over the regex `LineBased`
  extractor (handles multiline generics, arrow-function consts, overloads,
  nested members, and braces inside strings/comments).

  Each span is `{start_byte, end_byte, depth, has_body}`:
    * `start_byte`/`end_byte` — the verbatim slice to keep (body excluded when
      `has_body`, i.e. the span ends just before the body's `{`).
    * `depth` — nesting level, for indentation of members.
    * `has_body` — whether an elision marker should follow the signature.
  """

  use Rustler, otp_app: :async_token_prepper, crate: "atp_treesitter"

  @typedoc "A signature span: {start_byte, end_byte, depth, has_body}."
  @type span :: {non_neg_integer(), non_neg_integer(), non_neg_integer(), boolean()}

  @doc """
  Extract signature spans from TypeScript (`tsx: false`) or TSX (`tsx: true`)
  source. Returns `{:ok, spans}` or `{:error, :parse_error}`.

  When the NIF is not loaded (crate not compiled), the stub below raises; the
  skeletonizer catches this and falls back to the regex extractor.
  """
  @spec extract_spans(String.t(), boolean()) :: {:ok, [span()]} | {:error, atom()}
  def extract_spans(_source, _tsx), do: :erlang.nif_error(:nif_not_loaded)
end
