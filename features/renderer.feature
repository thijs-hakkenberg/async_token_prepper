Feature: View rendering with fidelity and staleness banner
  As a consumer of the read-view
  I want each rendered file to declare its language, fidelity and source sha
  So that I know how much to trust it and how stale it is

  Scenario: An Elixir file renders exact fidelity with a banner
    Given the source file "lib/demo.ex" at sha "abc123" with content:
      """
      defmodule Demo do
        def hello, do: :world
      end
      """
    When the file is rendered
    Then the rendered fidelity is exact
    And the rendered view has a banner naming language "elixir"
    And the rendered view has a banner naming source sha "abc123"
    And the rendered body does not contain ":world"

  Scenario: A TypeScript file renders exact fidelity via tree-sitter
    Given the source file "src/app.ts" at sha "def456" with content:
      """
      export function f(): void {
        doWork();
      }
      """
    When the file is rendered
    Then the rendered fidelity is exact
    And the rendered body does not contain "doWork()"

  Scenario: An unknown binary-ish file renders raw fallback
    Given the source file "data.bin" at sha "000000" with content:
      """
      some opaque payload
      """
    When the file is rendered
    Then the rendered fidelity is raw_fallback
