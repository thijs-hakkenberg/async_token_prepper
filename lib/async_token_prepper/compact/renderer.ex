defmodule AsyncTokenPrepper.Compact.Renderer do
  @moduledoc """
  Renders a single source file into its read-view form.

  Dispatches to the right skeletonizer by detected language, prepends a banner
  that declares the language, fidelity and the source sha the view was built
  from (the staleness/trust contract), and computes the token estimates and
  content hash the manifest needs.

  Token counts are honest estimates (`chars/4` proxy), not exact tokenizer
  counts — the field names carry the `_est` suffix so nobody mistakes them for
  ground truth.
  """

  alias AsyncTokenPrepper.Compact.{LanguageDetector, Rendered}
  alias AsyncTokenPrepper.Compact.Skeletonizer

  @chars_per_token 4

  @doc """
  Render `source` (the file's content) located at `path`, built from `sha`.
  """
  @spec render(String.t(), String.t(), String.t()) :: Rendered.t()
  def render(path, sha, source) when is_binary(source) do
    language = LanguageDetector.detect(path)
    {body, fidelity} = skeletonize(language, source)
    view = banner(path, sha, language, fidelity) <> "\n" <> body

    %Rendered{
      source_path: path,
      source_sha: sha,
      language: language,
      fidelity: fidelity,
      view: view,
      view_content_hash: hash(view),
      source_tokens_est: est_tokens(source),
      view_tokens_est: est_tokens(view)
    }
  end

  defp skeletonize(:elixir, source) do
    {:ok, body, fidelity} = Skeletonizer.Elixir.skeletonize(source)
    {IO.iodata_to_binary(body), fidelity}
  end

  defp skeletonize(:typescript, source) do
    # Prefer the grammar-accurate tree-sitter skeletonizer; it falls back to the
    # regex LineBased extractor internally if the NIF is unavailable.
    {:ok, body, fidelity} = Skeletonizer.TreeSitter.skeletonize(source)
    {body, fidelity}
  end

  defp skeletonize(lang, source) when lang in [:markdown, :prose] do
    {AsyncTokenPrepper.Compact.DocReducer.reduce(source), :exact}
  end

  # Unknown / binary-ish: never invent structure. Return the source verbatim,
  # flagged raw_fallback so consumers know it is not a skeleton.
  defp skeletonize(:unknown, source), do: {source, :raw_fallback}

  defp banner(path, sha, language, fidelity) do
    """
    # --- async_token_prepper read-view ---
    # source: #{path}
    # source_sha: #{sha}
    # language: #{language}
    # fidelity: #{fidelity}
    # NOTE: read-only view; bodies may be elided. Edit the real file, not this.
    # --------------------------------------\
    """
  end

  defp est_tokens(text), do: div(String.length(text), @chars_per_token)

  defp hash(text), do: :crypto.hash(:sha256, text) |> Base.encode16(case: :lower)
end
