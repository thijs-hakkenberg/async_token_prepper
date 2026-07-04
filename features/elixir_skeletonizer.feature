Feature: Faithful Elixir skeletonization
  As the harness
  I want to reduce Elixir source to an AST-exact skeleton
  So that an LLM reads signatures, types and docs without bodies — and never a fabricated one

  The governing invariant: everything the skeleton shows is real. Bodies may be
  elided, but no signature, spec, or name is ever invented or rewritten.

  Scenario: Function heads are kept and bodies elided
    Given the Elixir source:
      """
      defmodule Demo do
        @spec add(integer(), integer()) :: integer()
        def add(a, b) do
          a + b
        end

        defp secret(x), do: x * 42
      end
      """
    When it is skeletonized as elixir
    Then the fidelity is exact
    And the skeleton contains "def add(a, b)"
    And the skeleton contains "defp secret(x)"
    And the skeleton contains "@spec add(integer(), integer()) :: integer()"
    And the skeleton does not contain "a + b"
    And the skeleton does not contain "x * 42"

  Scenario: Module attributes, docs and directives are preserved
    Given the Elixir source:
      """
      defmodule Documented do
        @moduledoc "The top-level module doc."
        use GenServer
        alias Foo.Bar
        import Kernel, only: [+: 2]

        @doc "Adds one."
        def inc(n), do: n + 1
      end
      """
    When it is skeletonized as elixir
    Then the skeleton contains "@moduledoc"
    And the skeleton contains "use GenServer"
    And the skeleton contains "alias Foo.Bar"
    And the skeleton contains "def inc(n)"

  Scenario: The skeleton is itself valid Elixir that re-parses
    Given the Elixir source:
      """
      defmodule Reparse do
        def a, do: 1
        def b(x, y), do: x - y
      end
      """
    When it is skeletonized as elixir
    Then the skeleton re-parses as valid elixir

  Scenario: Invalid source degrades to raw fallback rather than fabricating
    Given the Elixir source:
      """
      defmodule Broken do
        def oops(
      """
    When it is skeletonized as elixir
    Then the fidelity is raw_fallback
