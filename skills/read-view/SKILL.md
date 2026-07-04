---
name: read-view
description: Orient in a codebase using async_token_prepper's compacted read-view over MCP before reading raw files. Use when exploring or understanding a repo that has a maintained read-view, to spend fewer tokens on orientation.
argument-hint: [repo-id-or-path]
---

# Using the compacted read-view

`async_token_prepper` maintains an ahead-of-time compacted view of a codebase on a
`ctx/read-view` git branch, served over MCP. Use it to orient cheaply, then read
real files only where you need exact detail.

## When to use the read-view vs. the real file

- **Orientation, structure, "what functions exist here", "what does this module
  expose"** → use the read-view. It is signatures + types + docs with bodies elided,
  so it costs a fraction of the tokens.
- **Exact implementation, a bug in a body, anything you will edit** → read the REAL
  source file. The read-view is read-only and its bodies are elided by design.

## Reading over MCP

The server exposes three tools:

- `list_view` — list files in the view with their language and fidelity.
- `get_manifest` — source sha, totals, and per-file metadata for the whole view.
- `read_view {path}` — one file's skeleton, returned WITH metadata:
  - `fidelity`: `exact` (Elixir AST — trust it), `heuristic` (copy-only line
    extraction — real but possibly incomplete), or `raw_fallback` (not a skeleton).
  - `source_sha`: the commit the view was built from. Compare against the current
    HEAD to judge staleness; if they differ and you need current detail, read the
    real file.

## Rule

Never edit the read-view. It is a derived artifact — the harness overwrites it each
generation. Edit the real source on the feature branch; the read-view catches up.

## Launching the server

```bash
mix atp.serve --repo <repo_id>     # stdio MCP server
```

Register it as an MCP server in your client (e.g. Claude Code) pointing at that
command.
