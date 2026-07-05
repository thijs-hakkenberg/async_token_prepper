# async_token_prepper

An Elixir/OTP harness that maintains an **ahead-of-time, read-optimized "LLM read
view"** of a codebase — continuously, in the background, as a durable git branch.

The coding agent keeps **writing** to its real feature branch. The harness keeps a
separate `ctx/read-view` branch (in its own worktree) holding a compacted version
of the code + prose: signatures, types and doc comments with function bodies
elided, docs reduced to outline + lede. The view "may not run, but has everything
an LLM needs to read" — so reads are instant, with zero request-time latency.

## Why this is different from inline compressors

Tools like Headroom and lean-ctx compress **inline at request time** — a proxy/MCP
layer that compacts synchronously in the hot path. This harness does the opposite:
it **materializes** the compacted view ahead of time into a git artifact that
persists even when the harness is down, is diffable and inspectable, and costs the
agent nothing to read.

## Faithfulness (the governing principle)

Deterministic passes are exact and are ground truth. The LLM never writes a
signature or a fact — it only produces clearly-labelled, physically-separated
*advisory* prose. A view that hallucinates a signature is worse than no view.

| Language | Skeletonizer | Fidelity |
|---|---|---|
| Elixir | AST-exact (`Code.string_to_quoted`), verbatim slices, bodies elided; re-parses | `:exact` |
| TS/TSX | **tree-sitter NIF** — grammar-accurate span extraction; verbatim slices; handles multiline generics, arrow-function consts, overloads, nested members, braces-in-strings | `:exact` |
| TS/JS (fallback) | copy-only regex line extraction when the NIF is unavailable | `:heuristic` |
| Markdown/prose | outline + first sentence per section | `:exact` |
| unknown/binary | passthrough / stub — never fabricated | `:raw_fallback` |

The tree-sitter extractor (Rust NIF via Rustler, `native/atp_treesitter`) never
fabricates: it returns byte-range *spans* and the Elixir side slices the original
source verbatim — tree-sitter only decides *where* to cut. If the native crate is
not built, TS transparently falls back to the regex extractor (`:heuristic`), so
coverage is never lost.

The default `profile` is `:faithful` (LLM off — the pipeline is 100%
deterministic). `:faithful_plus_advisory` turns the local model on for the
advisory passes below.

## Where the local model is used

Under `:faithful_plus_advisory`, a local Ollama model (OpenAI-compatible endpoint,
no API key) is invoked during a generation for two things, both **gated** and
**advisory-only** — they append to, never replace, the deterministic output:

- **Per-file advisory prose** (`Advisor`) — 1–3 plain sentences describing a
  module's or doc's purpose, appended below the skeleton in a block labelled
  `advisory summary (LLM-generated, may be inaccurate)`.
- **Conversation digests** — the advisory `session_intent` / `decisions` /
  `pending_tasks` summary that follows the deterministic transcript facts.

Every model call runs through the same guards: a zero-token completion (model
never ran), a truncated one (`completion_tokens == max_tokens` or a `length`
finish), or empty/invalid content all return `:skip`, and the advisory is simply
omitted. `HealthGate` runs a control probe before advisory generation; if the
model is `:degraded`, all advisory work is skipped and the deterministic view
still ships.

> Note: use a non-reasoning model (e.g. the gemma coder tag) or a generous
> `max_tokens` for advisory work. A reasoning model that emits its trace before
> the answer can hit the token cap with empty `content` — the truncation guard
> correctly rejects that as `:skip` rather than emit a partial summary.

## What it compacts

1. **The repo** — code skeletons + reduced docs → `ctx/read-view` worktree, with
   optional per-file advisory prose under `:faithful_plus_advisory`.
2. **The conversation chain** — Claude Code transcripts (located by the repo's
   path slug under `~/.claude/projects/`), compacted into
   `context/conversations/<session>.md`: a deterministic phase (exact tool
   histogram, file categorisation, errors with resolution status, token usage
   **summed from the real `usage` fields**) plus, under the advisory profile, a
   gated LLM summary. (Ported from the opencode hybrid-compaction PR.)

## Architecture

```
Application
├── Config.Store · Telemetry
├── Finch · LLM.HealthGate                      # shared local-inference resource
├── Repo.Registry · Repo.DynamicSup             # per-repo, fault-isolated
│   └── (per repo) WorktreeManager · Watcher · JobCoordinator
└── Job.TaskSupervisor · MCP.Server
```

- **WorktreeManager** — the only process that shells git for a repo (serialized
  mailbox, no global lock). Bootstraps the orphan read-view worktree outside the
  source tree; commits a generation only when the tree changed, labelled with the
  source sha.
- **Generation** — lists tracked files at a sha, reads via `git show` (no checkout),
  renders each, optionally appends advisory prose (`Advisor`) and compacts the
  repo's transcripts (`Transcript.Locator`/`Digest`) into `context/conversations/`,
  and writes `context/MANIFEST.json`.
- **Watcher** — cancel-and-reset debounce so an event burst collapses to one
  generation off a consistent HEAD snapshot.
- **MCP.Server** — the consumption surface. `read_view` returns the skeleton **plus**
  `{source_sha, fidelity, language}` so the agent knows how stale/trustworthy it is
  and when to fall back to the real file.

## Usage

```bash
mix deps.get
mix test                      # 70 BDD scenarios (Gherkin .feature files)

# one-shot generation for a configured repo
mix atp.gen --repo my_repo

# serve a repo's read-view over MCP (stdio) — launch from an MCP client
mix atp.serve --repo my_repo

# real background-loop smoke test against the live local model (needs Ollama up)
mix atp.smoke
```

Configure repos in `config/dev.exs`:

```elixir
config :async_token_prepper,
  repos: [
    %{
      id: "my_repo",
      path: "/path/to/repo",
      source_ref: "HEAD",
      include: ["lib/**", "*.md"],
      exclude: ["_build/**", "deps/**"],
      profile: :faithful          # or :faithful_plus_advisory
    }
  ]
```

## Testing

Every behaviour has a Gherkin `.feature` file (under `features/`, compiled to
ExUnit by Cabbage) in parity with the implementation. `mix test` (70 scenarios)
covers the faithfulness invariants, transcript facts with hand-computed token
sums, git worktree lifecycle, LLM gating (Bypass-backed), and the full pipeline
end-to-end — all with fake HTTP / mocked providers, so it is fast and needs no
model.

### Real background-loop smoke test

`mix atp.smoke` is the end-to-end proof against a **live** local model. It is not
part of `mix test` (it needs Ollama up and takes minutes on a 12B model). It
seeds a throwaway git repo, starts the actual per-repo `WorktreeManager` /
`JobCoordinator` / `Watcher` under the app's supervisor with the
`:faithful_plus_advisory` profile, fires a change event, and waits for the
debounced background generation to materialize — then asserts the read-view got a
commit whose skeleton omits bodies and whose view carries a real LLM-generated
advisory block, with the manifest recording `health: ok`.

The `Watcher` runs each generation in a supervised `Task` (not inline), so it
stays responsive to further events while a slow model call is in flight.
