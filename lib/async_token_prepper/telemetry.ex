defmodule AsyncTokenPrepper.Telemetry do
  @moduledoc """
  Attaches handlers for the harness's telemetry events and logs them.

  The key events are the LLM request lifecycle (`[:atp, :llm, :request, :stop]`),
  which carries duration and token counts, and the compaction generation events.
  Watching these is how silent LLM degradation becomes observable.
  """

  use GenServer

  require Logger

  @events [
    [:atp, :llm, :request, :stop],
    [:atp, :llm, :request, :exception],
    [:atp, :compact, :generation, :stop]
  ]

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(_opts) do
    :telemetry.attach_many(
      "atp-telemetry-logger",
      @events,
      &__MODULE__.handle_event/4,
      %{}
    )

    {:ok, %{}}
  end

  @doc false
  def handle_event([:atp, :llm, :request, :stop], measurements, metadata, _config) do
    Logger.debug(fn ->
      "atp.llm model=#{metadata[:model]} " <>
        "prompt=#{measurements[:prompt_tokens]} completion=#{measurements[:completion_tokens]} " <>
        "truncated=#{measurements[:truncated]} dur_ms=#{div(measurements[:duration] || 0, 1_000_000)}"
    end)
  end

  def handle_event([:atp, :llm, :request, :exception], _measurements, metadata, _config) do
    Logger.warning("atp.llm request failed: #{inspect(metadata[:reason])}")
  end

  def handle_event([:atp, :compact, :generation, :stop], measurements, metadata, _config) do
    Logger.info(fn ->
      "atp.compact repo=#{metadata[:repo_id]} files=#{measurements[:file_count]} " <>
        "ratio=#{measurements[:overall_ratio]}"
    end)
  end

  def handle_event(_event, _measurements, _metadata, _config), do: :ok
end
