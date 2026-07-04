defmodule AsyncTokenPrepper.Compact.Skeletonizer do
  @moduledoc """
  Behaviour for reducing source to a read-optimised skeleton.

  Every implementation must satisfy the faithfulness contract: the returned
  skeleton contains only content that is verifiably present in the source
  (signatures, types, doc comments, directives). Bodies and details may be
  elided; nothing may be fabricated or rewritten.

  The returned `fidelity` tells the consumer how the skeleton was produced:

    * `:exact`        — derived from a real parse (e.g. Elixir AST). Trustworthy
                        by construction; the skeleton re-parses.
    * `:heuristic`    — derived by copy-only line extraction (no grammar parse).
                        Every emitted line is a verbatim source substring, but
                        some real declarations may have been omitted.
    * `:raw_fallback` — could not skeletonize; the whole source (or a stub) is
                        returned unchanged. Never a fabrication.
  """

  @type fidelity :: :exact | :heuristic | :raw_fallback
  @type opts :: keyword()

  @callback skeletonize(source :: String.t(), opts()) ::
              {:ok, iodata(), fidelity()} | {:error, term()}
end
