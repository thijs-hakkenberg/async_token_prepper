defmodule AsyncTokenPrepper.MCP.Server do
  @moduledoc """
  Minimal MCP (Model Context Protocol) server over JSON-RPC 2.0.

  `handle/2` is a pure function from a decoded JSON-RPC request map (plus the
  read-view root) to a response map, so the protocol is fully unit-testable.
  `run/1` wraps it in a newline-delimited stdio loop for a real MCP client.

  Supported methods: `initialize`, `tools/list`, `tools/call` (dispatching to
  `MCP.Tools`). Unknown methods return a JSON-RPC method-not-found error.
  """

  alias AsyncTokenPrepper.MCP.Tools

  @protocol_version "2024-11-05"

  @doc "Handle one decoded JSON-RPC request against the given view root."
  @spec handle(map(), String.t()) :: map()
  def handle(%{"method" => method} = req, view_root) do
    id = Map.get(req, "id")
    params = Map.get(req, "params", %{})
    dispatch(method, params, id, view_root)
  end

  defp dispatch("initialize", _params, id, _root) do
    result(id, %{
      "protocolVersion" => @protocol_version,
      "capabilities" => %{"tools" => %{}},
      "serverInfo" => %{"name" => "async_token_prepper", "version" => "0.1.0"}
    })
  end

  defp dispatch("tools/list", _params, id, _root) do
    result(id, %{"tools" => Tools.definitions()})
  end

  defp dispatch("tools/call", params, id, root) do
    name = params["name"]
    args = params["arguments"] || %{}

    case call_tool(name, args, root) do
      {:ok, payload} -> result(id, tool_content(payload))
      {:error, reason} -> error(id, -32000, "tool error: #{inspect(reason)}")
    end
  end

  defp dispatch(_method, _params, id, _root) do
    error(id, -32601, "method not found")
  end

  defp call_tool("list_view", _args, root), do: Tools.list_view(root)
  defp call_tool("get_manifest", _args, root), do: Tools.get_manifest(root)
  defp call_tool("read_view", %{"path" => path}, root), do: Tools.read_view(root, path)
  defp call_tool("read_view", _args, _root), do: {:error, :missing_path}
  defp call_tool(name, _args, _root), do: {:error, {:unknown_tool, name}}

  # MCP tool results wrap content as a list of typed blocks; we return the tool
  # payload as pretty JSON text.
  defp tool_content(payload) do
    %{"content" => [%{"type" => "text", "text" => Jason.encode!(payload, pretty: true)}]}
  end

  defp result(id, result), do: %{"jsonrpc" => "2.0", "id" => id, "result" => result}

  defp error(id, code, message) do
    %{"jsonrpc" => "2.0", "id" => id, "error" => %{"code" => code, "message" => message}}
  end

  @doc "Run a newline-delimited JSON-RPC stdio loop against `view_root`."
  @spec run(String.t()) :: :ok
  def run(view_root) do
    case IO.read(:stdio, :line) do
      :eof ->
        :ok

      {:error, _} ->
        :ok

      line ->
        line
        |> String.trim()
        |> handle_line(view_root)

        run(view_root)
    end
  end

  defp handle_line("", _root), do: :ok

  defp handle_line(line, view_root) do
    case Jason.decode(line) do
      {:ok, req} ->
        req
        |> handle(view_root)
        |> emit()

      {:error, _} ->
        emit(error(nil, -32700, "parse error"))
    end
  end

  defp emit(response), do: IO.puts(Jason.encode!(response))
end
