defmodule AsyncTokenPrepper.Features.GenerationAdvisoryTest do
  use Cabbage.Feature, async: false, file: "generation_advisory.feature"

  import Mox

  alias AsyncTokenPrepper.Generation
  alias AsyncTokenPrepper.LLM.{Completion, ProviderMock}
  alias AsyncTokenPrepper.Test.GitSandbox
  alias AsyncTokenPrepper.Transcript.Locator

  setup :set_mox_from_context
  setup :verify_on_exit!

  @src "defmodule Demo do\n  @moduledoc \"demo\"\n  def hello(x) do\n    x * 2\n  end\nend\n"

  defp profile_atom("faithful"), do: :faithful
  defp profile_atom("faithful_plus_advisory"), do: :faithful_plus_advisory

  defp seed(profile, extra \\ %{}) do
    {repo, root} = GitSandbox.create("gadv#{System.unique_integer([:positive])}")
    sha = GitSandbox.commit(repo, %{"lib/demo.ex" => @src}, "init")
    repo = struct(repo, Map.merge(%{profile: profile}, extra))
    on_exit(fn -> GitSandbox.cleanup(root) end)
    {repo, sha, root}
  end

  defgiven ~r/^a seeded repo under profile "(?<profile>\w+)"$/, %{profile: profile}, state do
    {repo, sha, _root} = seed(profile_atom(profile))
    {:ok, state |> Map.put(:repo, repo) |> Map.put(:sha, sha)}
  end

  defgiven ~r/^a seeded repo under profile "(?<profile>\w+)" with a transcript in a fixture projects dir$/,
           %{profile: profile},
           state do
    {repo, sha, root} = seed(profile_atom(profile), %{compact_transcripts: true})

    projects_dir = Path.join(root, "projects")
    dir = Path.join(projects_dir, Locator.slug(repo.path))
    File.mkdir_p!(dir)

    File.write!(
      Path.join(dir, "sess1.jsonl"),
      ~s({"type":"user","promptSource":"user","message":{"role":"user","content":"do the thing"}}\n) <>
        ~s({"type":"assistant","message":{"content":[{"type":"tool_use","id":"t","name":"Read","input":{"file_path":"lib/demo.ex"}}],"usage":{"input_tokens":10,"output_tokens":5}}}\n)
    )

    {:ok, state |> Map.put(:repo, repo) |> Map.put(:sha, sha) |> Map.put(:projects_dir, projects_dir)}
  end

  defp stub_prose(prose) do
    stub(ProviderMock, :chat, fn _m, _o ->
      {:ok, %Completion{content: prose, model: "t", prompt_tokens: 20, completion_tokens: 10, truncated?: false}}
    end)
  end

  defwhen ~r/^a generation runs with a stub model returning prose "(?<prose>[^"]+)"$/, %{prose: prose}, state do
    stub_prose(prose)
    {:ok, {files, manifest}} = Generation.run(state.repo, state.sha, health: :ok, provider: ProviderMock)
    {:ok, state |> Map.put(:files, files) |> Map.put(:manifest, manifest)}
  end

  defwhen ~r/^a generation runs with health degraded$/, _m, state do
    {:ok, {files, manifest}} = Generation.run(state.repo, state.sha, health: :degraded, provider: ProviderMock)
    {:ok, state |> Map.put(:files, files) |> Map.put(:manifest, manifest)}
  end

  defwhen ~r/^a generation runs compacting transcripts$/, _m, state do
    {:ok, {files, manifest}} =
      Generation.run(state.repo, state.sha,
        health: :ok,
        provider: ProviderMock,
        projects_dir: state.projects_dir
      )

    {:ok, state |> Map.put(:files, files) |> Map.put(:manifest, manifest)}
  end

  defp advisory_lines(files) do
    files
    |> Enum.filter(fn {_p, c} -> is_binary(c) end)
    |> Enum.filter(fn {_p, c} -> String.contains?(c, "advisory summary (LLM-generated") end)
  end

  defthen ~r/^no view contains an advisory block$/, _m, state do
    assert advisory_lines(state.files) == []
    {:ok, state}
  end

  defthen ~r/^some view contains an advisory block$/, _m, state do
    refute advisory_lines(state.files) == []
    {:ok, state}
  end

  defthen ~r/^the advisory block is clearly labelled LLM-generated$/, _m, state do
    {_p, content} = advisory_lines(state.files) |> hd()
    assert String.contains?(content, "advisory summary (LLM-generated, may be inaccurate)")
    {:ok, state}
  end

  defthen ~r/^the deterministic skeleton is still present$/, _m, state do
    {_p, content} = advisory_lines(state.files) |> hd()
    assert String.contains?(content, "def hello(x)")
    refute String.contains?(content, "x * 2")
    {:ok, state}
  end

  defp find_file(files, needle) do
    Enum.find(files, fn {p, _c} -> String.contains?(p, needle) end)
  end

  defthen ~r/^a conversation digest is produced$/, _m, state do
    assert {path, _content} = find_file(state.files, "context/conversations/")
    assert String.ends_with?(path, "sess1.md")
    {:ok, state}
  end

  defthen ~r/^the digest contains the ground truth section$/, _m, state do
    {_path, content} = find_file(state.files, "context/conversations/")
    assert String.contains?(content, "## Ground truth")
    {:ok, state}
  end

  defthen ~r/^the manifest lists the conversation$/, _m, state do
    assert Enum.any?(state.manifest["conversations"] || [], &String.contains?(&1, "sess1.md"))
    {:ok, state}
  end
end
