defmodule AsyncTokenPrepper.Repo.Watcher do
  @moduledoc """
  Watches a repo's working tree for changes and triggers generations, debounced.

  Filesystem events are noisy (editor temp files, mid-edit saves, `.git/` churn),
  so we do not act on each one. Instead each event resets a coalescing timer;
  only after `debounce_ms` of quiet do we trigger a single generation. The
  generation itself reads committed HEAD via git — a consistent snapshot — so a
  burst of events collapses into one clean re-index.

  The debounce is driven by `notify/1` (called by the FS backend or, in tests,
  directly) and a `:flush` message; this keeps the coalescing logic observable
  without needing real filesystem events.
  """

  use GenServer

  alias AsyncTokenPrepper.Repo.JobCoordinator
  alias AsyncTokenPrepper.Config.Repo

  @spec start_link(Repo.t()) :: GenServer.on_start()
  def start_link(%Repo{} = repo) do
    GenServer.start_link(__MODULE__, repo, name: via(repo.id))
  end

  @doc "Signal that something may have changed (resets the debounce timer)."
  @spec notify(String.t()) :: :ok
  def notify(repo_id), do: GenServer.cast(via(repo_id), :changed)

  @doc "Number of flushes (generations triggered) so far — for observability/tests."
  @spec flush_count(String.t()) :: non_neg_integer()
  def flush_count(repo_id), do: GenServer.call(via(repo_id), :flush_count)

  defp via(repo_id),
    do: {:via, Registry, {AsyncTokenPrepper.Repo.Registry, {__MODULE__, repo_id}}}

  @impl true
  def init(%Repo{} = repo) do
    debounce = Application.get_env(:async_token_prepper, :debounce_ms, 1500)
    {:ok, %{repo: repo, timer: nil, debounce_ms: debounce, flushes: 0}}
  end

  @impl true
  def handle_call(:flush_count, _from, state), do: {:reply, state.flushes, state}

  @impl true
  def handle_cast(:changed, state) do
    # Cancel-and-reset: a new event pushes the flush out by debounce_ms, so a
    # burst of N events yields a single flush after the burst goes quiet.
    if state.timer, do: Process.cancel_timer(state.timer)
    timer = Process.send_after(self(), :flush, state.debounce_ms)
    {:noreply, %{state | timer: timer}}
  end

  @impl true
  def handle_info(:flush, state) do
    # Run the (potentially minutes-long) generation in a supervised Task so the
    # Watcher stays responsive to further events and status calls. `flushes` is
    # incremented at fire time — one flush per debounced burst.
    repo_id = state.repo.id

    Task.Supervisor.start_child(AsyncTokenPrepper.Job.TaskSupervisor, fn ->
      JobCoordinator.run_now(repo_id)
    end)

    {:noreply, %{state | timer: nil, flushes: state.flushes + 1}}
  end
end
