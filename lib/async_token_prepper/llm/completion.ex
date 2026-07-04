defmodule AsyncTokenPrepper.LLM.Completion do
  @moduledoc """
  Result of a chat completion, carrying the content plus the token telemetry
  needed to detect the two failure modes documented in the harness gotchas:

    * `total_tokens == 0` means the model never actually ran (the request
      short-circuited); this must be treated as an error, not "empty output".
    * `completion_tokens == max_tokens` means the output was truncated
      mid-generation; `truncated?` surfaces this so validators can reject a
      half-written JSON payload rather than emit a partial summary.
  """

  @enforce_keys [:content, :model, :prompt_tokens, :completion_tokens]
  defstruct content: "",
            model: nil,
            prompt_tokens: 0,
            completion_tokens: 0,
            truncated?: false

  @type t :: %__MODULE__{
          content: String.t(),
          model: String.t() | nil,
          prompt_tokens: non_neg_integer(),
          completion_tokens: non_neg_integer(),
          truncated?: boolean()
        }

  @doc "Total tokens consumed by the call (prompt + completion)."
  @spec total_tokens(t()) :: non_neg_integer()
  def total_tokens(%__MODULE__{prompt_tokens: p, completion_tokens: c}), do: p + c
end
