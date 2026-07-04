defmodule AsyncTokenPrepper.Manifest do
  @moduledoc """
  Builds the `context/MANIFEST.json` that maps each source file to its rendered
  view, with content hashes, fidelity, and token estimates. This is the contract
  the consumption surface (MCP server) reads to answer staleness/trust queries.

  Token counts carry the `_est` suffix because they are a `chars/4` proxy, not
  exact tokenizer counts — the field names keep that honest.
  """

  alias AsyncTokenPrepper.Compact.Rendered

  @generator_version "0.1.0"

  @doc """
  Build the manifest map for a generation.

    * `rendered` — list of `Rendered` structs (one per source file).
    * `source_sha` — the sha this generation reflects.
    * `health` — the LLM health verdict at generation time (`:ok | :degraded`).
  """
  @spec build([Rendered.t()], String.t(), atom()) :: map()
  def build(rendered, source_sha, health \\ :ok) do
    entries = Enum.map(rendered, &entry/1)
    total_src = Enum.sum(Enum.map(rendered, & &1.source_tokens_est))
    total_view = Enum.sum(Enum.map(rendered, & &1.view_tokens_est))

    %{
      "atp_version" => @generator_version,
      "source_sha" => source_sha,
      "health" => to_string(health),
      "file_count" => length(entries),
      "total_source_tokens_est" => total_src,
      "total_view_tokens_est" => total_view,
      "overall_ratio" => ratio(total_src, total_view),
      "files" => entries
    }
  end

  @doc "Serialize the manifest to pretty JSON."
  @spec encode(map()) :: String.t()
  def encode(manifest), do: Jason.encode!(manifest, pretty: true)

  @doc "The view path for a source file (mirrors the source path under a suffix rule)."
  @spec view_path(Rendered.t()) :: String.t()
  def view_path(%Rendered{source_path: path}), do: path

  defp entry(%Rendered{} = r) do
    %{
      "source_path" => r.source_path,
      "source_sha" => r.source_sha,
      "view_path" => view_path(r),
      "view_content_hash" => r.view_content_hash,
      "language" => to_string(r.language),
      "fidelity" => to_string(r.fidelity),
      "source_tokens_est" => r.source_tokens_est,
      "view_tokens_est" => r.view_tokens_est,
      "compression_ratio" => Rendered.compression_ratio(r)
    }
  end

  defp ratio(0, _view), do: 0.0
  defp ratio(src, view), do: Float.round(1.0 - view / src, 4)
end
