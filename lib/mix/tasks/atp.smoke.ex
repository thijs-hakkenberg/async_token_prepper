defmodule Mix.Tasks.Atp.Smoke do
  @moduledoc """
  Real background-loop smoke test against the default local model.

      mix atp.smoke

  Unlike `mix test` (which uses fake HTTP and mocked providers), this drives the
  ACTUAL supervised background loop end-to-end against the running Ollama model:

    1. seeds a throwaway git repo (under `System.tmp_dir`),
    2. starts the per-repo `WorktreeManager`, `JobCoordinator`, and `Watcher`
       under the app's `DynamicSupervisor`, using the `:faithful_plus_advisory`
       profile so the local model is actually invoked,
    3. fires `Watcher.notify/1` (the same signal a filesystem event would),
    4. waits for the debounced flush to run a real generation,
    5. asserts the read-view branch got a commit whose skeleton omits bodies and
       whose view carries a real LLM-generated advisory block.

  It is intentionally NOT part of `mix test`: it needs Ollama up and takes
  minutes on a 12B model. Exits non-zero on failure so it can gate CI that has a
  model available.

  Options:
    * `--model <tag>`  override the default model
    * `--timeout <ms>` per-call receive timeout (default 300000)
  """
  @shortdoc "Real background-loop smoke test against the local model"

  use Mix.Task

  alias AsyncTokenPrepper.Config.{Repo, Store}
  alias AsyncTokenPrepper.Repo.{WorktreeManager, JobCoordinator, Watcher}

  @impl true
  def run(argv) do
    {opts, _, _} = OptionParser.parse(argv, strict: [model: :string, timeout: :integer])
    Mix.Task.run("app.start")

    # Short debounce so the loop reacts promptly; keep the generous model timeout.
    timeout = opts[:timeout] || 300_000
    Store.put(Map.merge(Store.all(), %{debounce_ms: 300, query: query_cfg(opts, timeout)}))

    {repo, root} = seed_repo(opts)
    log("seeded repo at #{repo.path} (profile=#{repo.profile})")

    start_subtree!(repo)
    log("started WorktreeManager + JobCoordinator + Watcher")

    :ok = WorktreeManager.bootstrap(repo.id)
    fire_and_wait(repo)

    assert_read_view!(repo)

    File.rm_rf!(root)
    Mix.shell().info(IO.ANSI.green() <> "SMOKE PASS" <> IO.ANSI.reset())
  end

  # --- setup ---

  defp query_cfg(_opts, timeout) do
    (Store.all().query || %{})
    |> Map.put(:receive_timeout, timeout)
  end

  defp seed_repo(opts) do
    root = Path.join(System.tmp_dir!(), "atp-smoke-#{System.system_time(:second)}")
    src = Path.join(root, "src")
    cache = Path.join(root, "cache")
    File.mkdir_p!(Path.join(src, "lib"))
    File.mkdir_p!(cache)

    git!(src, ["init", "--initial-branch=main"])
    git!(src, ["config", "user.email", "smoke@atp.local"])
    git!(src, ["config", "user.name", "ATP Smoke"])

    File.write!(Path.join(src, "lib/greeter.ex"), greeter_source())
    git!(src, ["add", "-A"])
    git!(src, ["commit", "-m", "init"])

    provider = Store.all().llm_provider
    provider = if opts[:model], do: Map.put(provider, :model, opts[:model]), else: provider

    repo =
      Repo.new(
        %{
          id: "smoke",
          path: src,
          source_ref: "HEAD",
          read_view_path: Path.join([cache, "read-view"]),
          include: ["lib/**"],
          exclude: [],
          profile: :faithful_plus_advisory,
          compact_transcripts: false
        },
        cache
      )

    # Apply any model override globally so the client (which reads Store) uses it.
    Store.put(Map.put(Store.all(), :llm_provider, provider))

    {repo, root}
  end

  defp greeter_source do
    """
    defmodule Greeter do
      @moduledoc "Greets people, with configurable punctuation."

      @spec greet(String.t(), keyword()) :: String.t()
      def greet(name, opts \\\\ []) do
        punct = Keyword.get(opts, :punct, "!")
        prefix = Keyword.get(opts, :prefix, "Hello")
        "\#{prefix}, \#{name}\#{punct}"
      end
    end
    """
  end

  defp start_subtree!(repo) do
    for child <- [{WorktreeManager, repo}, {JobCoordinator, repo}, {Watcher, repo}] do
      case DynamicSupervisor.start_child(AsyncTokenPrepper.Repo.DynamicSup, child) do
        {:ok, _} -> :ok
        {:error, {:already_started, _}} -> :ok
        other -> Mix.raise("failed to start #{inspect(child)}: #{inspect(other)}")
      end
    end
  end

  # --- drive the loop ---

  defp fire_and_wait(repo) do
    log("firing change event; waiting for debounced generation (real model, be patient)...")
    Watcher.notify(repo.id)
    # The Watcher runs the (slow) generation synchronously in its flush handler,
    # so we don't poll the Watcher itself — we watch for the materialized commit
    # to appear in the read-view, which is decoupled from its mailbox.
    wait_for_materialization(repo, System.monotonic_time(:millisecond))
  end

  defp wait_for_materialization(%Repo{read_view_path: view} = repo, started_at) do
    committed? =
      match?(
        {_, 0},
        System.cmd("git", ["rev-parse", "--verify", "HEAD"], cd: view, stderr_to_stdout: true)
      ) and File.exists?(Path.join(view, "lib/greeter.ex"))

    elapsed = System.monotonic_time(:millisecond) - started_at

    cond do
      committed? ->
        log("generation materialized after #{elapsed}ms")
        # Give the Watcher a moment to finish its flush handler cleanly.
        Process.sleep(200)
        :ok

      elapsed > 600_000 ->
        Mix.raise("timed out waiting for the background generation to materialize")

      true ->
        Process.sleep(1_000)
        wait_for_materialization(repo, started_at)
    end
  end

  # --- assertions ---

  defp assert_read_view!(%Repo{read_view_path: view} = repo) do
    log_path = Path.join(view, "lib/greeter.ex")

    unless File.exists?(log_path) do
      Mix.raise("read-view file missing: #{log_path}")
    end

    content = File.read!(log_path)
    check!(String.contains?(content, "def greet(name, opts"), "skeleton keeps the signature")
    check!(not String.contains?(content, "Keyword.get(opts, :punct"), "skeleton elides the body")

    check!(
      String.contains?(content, "advisory summary (LLM-generated"),
      "real model produced an advisory block"
    )

    manifest = Path.join(view, "context/MANIFEST.json")
    check!(File.exists?(manifest), "manifest written")
    m = manifest |> File.read!() |> Jason.decode!()
    check!(m["health"] == "ok", "manifest records health=ok (model reachable)")

    log_commit(repo)
    log("advisory excerpt: " <> advisory_excerpt(content))
  end

  defp log_commit(%Repo{read_view_path: view}) do
    case System.cmd("git", ["log", "--format=%s", "-1"], cd: view, stderr_to_stdout: true) do
      {out, 0} -> log("read-view commit: #{String.trim(out)}")
      _ -> :ok
    end
  end

  defp advisory_excerpt(content) do
    content
    |> String.split("advisory summary (LLM-generated, may be inaccurate) ---\n")
    |> List.last()
    |> String.slice(0, 200)
    |> String.replace("\n", " ")
    |> String.trim()
  end

  defp check!(true, label), do: log("OK  #{label}")
  defp check!(false, label), do: Mix.raise("FAIL #{label}")

  defp log(msg), do: Mix.shell().info("• #{msg}")

  defp git!(dir, args) do
    case System.cmd("git", args, cd: dir, stderr_to_stdout: true) do
      {_out, 0} -> :ok
      {out, code} -> Mix.raise("git #{inspect(args)} failed (#{code}): #{out}")
    end
  end
end
