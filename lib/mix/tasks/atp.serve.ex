defmodule Mix.Tasks.Atp.Serve do
  @moduledoc """
  Serve the read-view of a repo over MCP (stdio JSON-RPC).

      mix atp.serve --repo <repo_id>
      mix atp.serve --view <path-to-read-view-worktree>

  With `--repo`, the read-view path is resolved from the configured repo. With
  `--view`, a path is used directly. Intended to be launched by an MCP client
  (e.g. Claude Code) as a stdio server.
  """
  @shortdoc "Serve a repo's compacted read-view over MCP (stdio)"

  use Mix.Task

  alias AsyncTokenPrepper.MCP.Server
  alias AsyncTokenPrepper.Config.Store

  @impl true
  def run(argv) do
    {opts, _, _} = OptionParser.parse(argv, strict: [repo: :string, view: :string])
    Mix.Task.run("app.start")

    view_root =
      cond do
        opts[:view] -> Path.expand(opts[:view])
        opts[:repo] -> repo_view!(opts[:repo])
        true -> Mix.raise("provide --repo <id> or --view <path>")
      end

    Server.run(view_root)
  end

  defp repo_view!(id) do
    case Store.repo(id) do
      nil -> Mix.raise("unknown repo id: #{id}")
      repo -> repo.read_view_path
    end
  end
end
