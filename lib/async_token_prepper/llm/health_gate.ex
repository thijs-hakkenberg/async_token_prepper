defmodule AsyncTokenPrepper.LLM.HealthGate do
  @moduledoc """
  Runs a known control probe against the model and holds the health verdict.

  This is the "always run a known control before trusting a result" discipline:
  a trivial prompt with a known-non-empty expected shape. If the probe errors,
  times out, or returns empty, the gate flips to `:degraded` and semantic passes
  short-circuit to `:skip` — the deterministic pipeline is unaffected, so the
  read-view keeps updating with faithful skeletons even when the LLM is down.
  """

  use GenServer

  alias AsyncTokenPrepper.LLM.Completion

  @probe_messages [
    %{role: "user", content: ~s(Reply with exactly this JSON: {"ok": true})}
  ]

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @doc "Current health verdict."
  @spec status(GenServer.server()) :: :ok | :degraded
  def status(server \\ __MODULE__), do: GenServer.call(server, :status)

  @doc "Run the control probe now and update the verdict."
  @spec probe(GenServer.server()) :: :ok | :degraded
  def probe(server \\ __MODULE__), do: GenServer.call(server, :probe, 30_000)

  @impl true
  def init(opts) do
    provider = Keyword.get(opts, :provider, AsyncTokenPrepper.LLM.Client)
    # Start optimistic; a probe (on demand or scheduled) sets the real verdict.
    {:ok, %{provider: provider, status: :ok, opts: opts}}
  end

  @impl true
  def handle_call(:status, _from, state), do: {:reply, state.status, state}

  def handle_call(:probe, _from, state) do
    status = run_probe(state.provider, state.opts)
    {:reply, status, %{state | status: status}}
  end

  defp run_probe(provider, opts) do
    case provider.chat(@probe_messages, opts) do
      {:ok, %Completion{} = c} ->
        if Completion.total_tokens(c) > 0 and c.content != "" and not c.truncated?,
          do: :ok,
          else: :degraded

      _ ->
        :degraded
    end
  end
end
