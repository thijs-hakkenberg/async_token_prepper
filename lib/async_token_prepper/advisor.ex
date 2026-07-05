defmodule AsyncTokenPrepper.Advisor do
  @moduledoc """
  Produces a short, advisory natural-language summary of a source artifact using
  the local model. This is the ONLY place the harness lets an LLM generate prose
  that goes into a view, and it is always:

    * **opt-in** — only invoked under the `:faithful_plus_advisory` profile;
    * **gated** — a zero-token, truncated, or empty completion returns `:skip`,
      so a non-run or half-written model output never lands in the view;
    * **clearly labelled and separated** — the caller wraps the result in a
      banner marking it LLM-generated and possibly inaccurate.

  The advisory prose never replaces the deterministic skeleton; it is appended
  after it. A hallucinated sentence in a labelled advisory block is a very
  different failure from a fabricated signature in the ground-truth skeleton.
  """

  alias AsyncTokenPrepper.LLM.Completion

  @provider Application.compile_env(
              :async_token_prepper,
              :llm_provider_impl,
              AsyncTokenPrepper.LLM.Client
            )

  @max_input_chars 6_000

  @doc """
  Summarize `text` of a given `kind` (`:doc | :module`) into 1–3 advisory
  sentences, or `:skip` if the model is unavailable/truncated/empty.
  """
  @spec summarize(String.t(), :doc | :module, keyword()) :: {:ok, String.t()} | :skip
  def summarize(text, kind, opts \\ []) when is_binary(text) do
    provider = Keyword.get(opts, :provider, @provider)
    messages = build_messages(text, kind)

    with {:ok, %Completion{} = c} <- provider.chat(messages, opts),
         :ok <- guard(c),
         prose when prose != "" <- String.trim(c.content) do
      {:ok, prose}
    else
      _ -> :skip
    end
  end

  defp guard(%Completion{truncated?: true}), do: :error

  defp guard(%Completion{} = c) do
    if Completion.total_tokens(c) == 0, do: :error, else: :ok
  end

  defp build_messages(text, kind) do
    system = """
    You write a terse advisory summary for a code read-view. Output 1-3 plain
    sentences, no markdown, no preamble. Describe purpose and notable behaviour.
    Base it ONLY on the provided text; do not invent names, files, or APIs.
    """

    subject =
      case kind do
        :doc -> "documentation file"
        :module -> "source module"
      end

    user = "Summarise this #{subject}:\n\n" <> truncate(text)
    [%{role: "system", content: system}, %{role: "user", content: user}]
  end

  defp truncate(text) when byte_size(text) <= @max_input_chars, do: text
  defp truncate(text), do: binary_part(text, 0, @max_input_chars)
end
