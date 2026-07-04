defmodule AsyncTokenPrepper.Features.MCPServerTest do
  use Cabbage.Feature, async: false, file: "mcp_server.feature"

  alias AsyncTokenPrepper.MCP.Server
  alias AsyncTokenPrepper.Repo.{WorktreeManager, JobCoordinator}
  alias AsyncTokenPrepper.Test.GitSandbox

  @elixir_src """
  defmodule Demo do
    @spec run(list()) :: :ok
    def run(items) do
      Enum.each(items, fn i -> IO.inspect(i) end)
      :ok
    end
  end
  """

  defgiven ~r/^a materialized read-view$/, _m, state do
    {repo, root} = GitSandbox.create("mcp#{System.unique_integer([:positive])}")
    sha = GitSandbox.commit(repo, %{"lib/demo.ex" => @elixir_src}, "init")
    on_exit(fn -> GitSandbox.cleanup(root) end)

    start_supervised!({WorktreeManager, repo})
    start_supervised!({JobCoordinator, repo})
    assert {:ok, :committed} = JobCoordinator.run_now(repo.id)

    {:ok, state |> Map.put(:repo, repo) |> Map.put(:sha, sha) |> Map.put(:view, repo.read_view_path)}
  end

  defwhen ~r/^the MCP request "(?<method>[^"]+)" is handled$/, %{method: method}, state do
    req = %{"jsonrpc" => "2.0", "id" => 1, "method" => method, "params" => %{}}
    {:ok, Map.put(state, :resp, Server.handle(req, state.view))}
  end

  defwhen ~r/^the tool "(?<tool>[^"]+)" is called for "(?<path>[^"]+)"$/, %{tool: tool, path: path}, state do
    req = %{
      "jsonrpc" => "2.0",
      "id" => 2,
      "method" => "tools/call",
      "params" => %{"name" => tool, "arguments" => %{"path" => path}}
    }

    {:ok, Map.put(state, :resp, Server.handle(req, state.view))}
  end

  defthen ~r/^the response has a result$/, _m, state do
    assert Map.has_key?(state.resp, "result")
    {:ok, state}
  end

  defthen ~r/^the result names the server "(?<name>[^"]+)"$/, %{name: name}, state do
    assert get_in(state.resp, ["result", "serverInfo", "name"]) == name
    {:ok, state}
  end

  defthen ~r/^the result lists a tool named "(?<name>[^"]+)"$/, %{name: name}, state do
    names = state.resp["result"]["tools"] |> Enum.map(& &1["name"])
    assert name in names
    {:ok, state}
  end

  defp tool_payload(state) do
    text = get_in(state.resp, ["result", "content"]) |> List.first() |> Map.get("text")
    Jason.decode!(text)
  end

  defthen ~r/^the tool result includes the fidelity "(?<fid>[^"]+)"$/, %{fid: fid}, state do
    assert tool_payload(state)["fidelity"] == fid
    {:ok, state}
  end

  defthen ~r/^the tool result includes the correct source sha$/, _m, state do
    assert tool_payload(state)["source_sha"] == state.sha
    {:ok, state}
  end

  defthen ~r/^the tool result content omits function bodies$/, _m, state do
    content = tool_payload(state)["content"]
    assert String.contains?(content, "def run(items)")
    refute String.contains?(content, "IO.inspect(i)")
    {:ok, state}
  end

  defthen ~r/^the response has an error$/, _m, state do
    assert Map.has_key?(state.resp, "error")
    {:ok, state}
  end

  defthen ~r/^the response error code is (?<code>-?\d+)$/, %{code: code}, state do
    assert state.resp["error"]["code"] == String.to_integer(code)
    {:ok, state}
  end
end
