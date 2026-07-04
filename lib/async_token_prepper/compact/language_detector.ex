defmodule AsyncTokenPrepper.Compact.LanguageDetector do
  @moduledoc """
  Detects a source file's language from its path extension.

  Returns an atom used to pick a skeletonizer. `:prose` routes to the doc
  reducer; `:unknown` routes to the passthrough/raw-fallback path. Content-based
  detection (shebangs) can be layered on later; extension is enough for the MVP
  language set.
  """

  @by_ext %{
    ".ex" => :elixir,
    ".exs" => :elixir,
    ".ts" => :typescript,
    ".tsx" => :typescript,
    ".js" => :typescript,
    ".jsx" => :typescript,
    ".mjs" => :typescript,
    ".cjs" => :typescript,
    ".md" => :markdown,
    ".markdown" => :markdown,
    ".rst" => :markdown,
    ".txt" => :prose,
    ".text" => :prose
  }

  @type language :: :elixir | :typescript | :markdown | :prose | :unknown

  @doc "Detect the language for a file path."
  @spec detect(String.t()) :: language()
  def detect(path) when is_binary(path) do
    ext = path |> Path.extname() |> String.downcase()
    Map.get(@by_ext, ext, :unknown)
  end
end
