defmodule AsyncTokenPrepper.LLM.Provider do
  @moduledoc """
  Behaviour for a chat-completion provider.

  The default implementation talks to a local Ollama instance over its
  OpenAI-compatible endpoint. Tests supply a `Mox` mock so the deterministic
  pipeline can be exercised without a running model.

  A completion is returned as `AsyncTokenPrepper.LLM.Completion` so callers can
  inspect token telemetry and the truncation flag rather than a bare string.
  """

  alias AsyncTokenPrepper.LLM.Completion

  @typedoc "A single chat message in OpenAI shape."
  @type message :: %{role: String.t(), content: String.t()}

  @typedoc "Per-call options (model, temperature, max_tokens, ...)."
  @type opts :: keyword()

  @callback chat([message()], opts()) :: {:ok, Completion.t()} | {:error, term()}
end
