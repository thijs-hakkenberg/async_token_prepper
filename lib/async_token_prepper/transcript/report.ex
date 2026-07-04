defmodule AsyncTokenPrepper.Transcript.Report do
  @moduledoc """
  Renders a conversation digest: the deterministic `Facts` as ground truth,
  followed — only when present — by a clearly-labelled advisory `Summary`.

  The two are physically separated by a heading that names the advisory section
  as LLM-generated and possibly inaccurate, so a reader never confuses the
  exact facts with the lossy summary.
  """

  alias AsyncTokenPrepper.Transcript.{Facts, Summary}

  @doc "Render facts plus an optional advisory summary to markdown."
  @spec render(Facts.t(), Summary.t() | nil) :: String.t()
  def render(%Facts{} = facts, summary \\ nil) do
    [ground_truth(facts), advisory(summary)]
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n\n")
  end

  defp ground_truth(%Facts{} = f) do
    """
    ## Ground truth (deterministic — exact)

    | metric | value |
    |---|---|
    | input tokens | #{f.input_tokens} |
    | output tokens | #{f.output_tokens} |
    | cache read tokens | #{f.cache_read_tokens} |
    | cache creation tokens | #{f.cache_creation_tokens} |
    | tools | #{format_tools(f.tool_calls)} |

    **Files modified:** #{format_list(f.files_modified)}
    **Files created:** #{format_list(f.files_created)}
    **Files read:** #{format_list(f.files_read)}
    **Errors:** #{format_errors(f.errors)}
    """
    |> String.trim_trailing()
  end

  defp advisory(nil), do: ""

  defp advisory(%Summary{} = s) do
    decisions =
      s.decisions
      |> Enum.map(fn d -> "- #{d.decision} — #{d.rationale}" end)
      |> Enum.join("\n")

    tasks = s.pending_tasks |> Enum.map(&"- #{&1}") |> Enum.join("\n")

    """
    ## Advisory summary (LLM-generated, may be inaccurate)

    **Intent:** #{s.session_intent}
    **Current state:** #{s.current_state}

    **Decisions:**
    #{decisions}

    **Pending tasks:**
    #{tasks}
    """
    |> String.trim_trailing()
  end

  defp format_tools(map) when map_size(map) == 0, do: "none"

  defp format_tools(map) do
    map |> Enum.sort() |> Enum.map(fn {k, v} -> "#{k}×#{v}" end) |> Enum.join(", ")
  end

  defp format_list([]), do: "none"
  defp format_list(list), do: Enum.join(list, ", ")

  defp format_errors([]), do: "none"

  defp format_errors(errors) do
    errors
    |> Enum.map(fn e -> if e.resolved, do: "resolved", else: "OPEN" end)
    |> Enum.frequencies()
    |> Enum.map(fn {k, v} -> "#{v} #{k}" end)
    |> Enum.join(", ")
  end
end
