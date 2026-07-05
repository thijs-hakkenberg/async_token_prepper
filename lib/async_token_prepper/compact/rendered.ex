defmodule AsyncTokenPrepper.Compact.Rendered do
  @moduledoc """
  The result of rendering one source file into its read-view form: the view
  text (banner + skeleton body) plus the metadata a manifest entry needs.
  """

  @enforce_keys [:source_path, :source_sha, :language, :fidelity, :view, :view_content_hash]
  defstruct source_path: nil,
            source_sha: nil,
            language: nil,
            fidelity: nil,
            view: "",
            view_content_hash: nil,
            source_tokens_est: 0,
            view_tokens_est: 0

  @type t :: %__MODULE__{
          source_path: String.t(),
          source_sha: String.t(),
          language: atom(),
          fidelity: AsyncTokenPrepper.Compact.Skeletonizer.fidelity(),
          view: String.t(),
          view_content_hash: String.t(),
          source_tokens_est: non_neg_integer(),
          view_tokens_est: non_neg_integer()
        }

  @doc "Compression ratio in [0.0, 1.0]; 0.0 when the source is empty."
  @spec compression_ratio(t()) :: float()
  def compression_ratio(%__MODULE__{source_tokens_est: 0}), do: 0.0

  def compression_ratio(%__MODULE__{source_tokens_est: s, view_tokens_est: v}) do
    Float.round(1.0 - v / s, 4)
  end

  @chars_per_token 4

  @doc """
  Append a clearly-labelled advisory prose block to a rendered view, recomputing
  the content hash and view token estimate. The advisory is physically separated
  from the deterministic skeleton and marked as LLM-generated, so it can never be
  mistaken for ground truth.
  """
  @spec append_advisory(t(), String.t()) :: t()
  def append_advisory(%__MODULE__{view: view} = r, prose) when is_binary(prose) do
    block =
      "\n\n# --- advisory summary (LLM-generated, may be inaccurate) ---\n" <>
        (prose |> String.split("\n") |> Enum.map_join("\n", &("# " <> &1)))

    new_view = view <> block

    %{
      r
      | view: new_view,
        view_content_hash: :crypto.hash(:sha256, new_view) |> Base.encode16(case: :lower),
        view_tokens_est: div(String.length(new_view), @chars_per_token)
    }
  end
end
