defmodule AsyncTokenPrepper.Features.LanguageDetectorTest do
  use Cabbage.Feature, async: true, file: "language_detector.feature"

  alias AsyncTokenPrepper.Compact.LanguageDetector

  defgiven ~r/^a file named "(?<path>[^"]+)"$/, %{path: path}, state do
    {:ok, Map.put(state, :path, path)}
  end

  defwhen ~r/^language detection runs$/, _matches, state do
    {:ok, Map.put(state, :language, LanguageDetector.detect(state.path))}
  end

  defthen ~r/^the language is (?<language>\w+)$/, %{language: language}, state do
    assert state.language == String.to_existing_atom(language)
    {:ok, state}
  end
end
