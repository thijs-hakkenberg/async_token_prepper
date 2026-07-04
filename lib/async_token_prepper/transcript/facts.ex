defmodule AsyncTokenPrepper.Transcript.Facts do
  @moduledoc """
  Ground-truth facts extracted deterministically from a Claude Code transcript.

  Every field here is derived by parsing the JSONL without any LLM involvement,
  so it is exact and reproducible. Token counts are summed from the real
  `message.usage` fields the transcript records — not estimated. This struct is
  rendered verbatim into the read-view; the advisory LLM summary (if any) is a
  separate, clearly-labelled section.
  """

  @enforce_keys []
  defstruct files_read: [],
            files_modified: [],
            files_created: [],
            tool_calls: %{},
            errors: [],
            input_tokens: 0,
            output_tokens: 0,
            cache_read_tokens: 0,
            cache_creation_tokens: 0,
            user_prompts: []

  @type error :: %{message: String.t(), resolved: boolean()}

  @type t :: %__MODULE__{
          files_read: [String.t()],
          files_modified: [String.t()],
          files_created: [String.t()],
          tool_calls: %{optional(String.t()) => non_neg_integer()},
          errors: [error()],
          input_tokens: non_neg_integer(),
          output_tokens: non_neg_integer(),
          cache_read_tokens: non_neg_integer(),
          cache_creation_tokens: non_neg_integer(),
          user_prompts: [String.t()]
        }

  @doc "Total non-cache tokens (input + output)."
  @spec total_tokens(t()) :: non_neg_integer()
  def total_tokens(%__MODULE__{input_tokens: i, output_tokens: o}), do: i + o
end
