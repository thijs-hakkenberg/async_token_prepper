Feature: Faithful line-based skeletonization (TypeScript)
  As the harness with no grammar parser for TypeScript
  I want copy-only signature extraction that never fabricates
  So that everything the skeleton shows is a verbatim slice of the source

  The invariant is stronger than "looks right": every non-marker line emitted
  MUST be a verbatim substring of the original source. Omission is safe;
  rewriting or inventing a signature is not. Fidelity is always :heuristic.

  Scenario: Exported function signatures are kept, bodies elided
    Given the TypeScript source:
      """
      export function add(a: number, b: number): number {
        const sum = a + b;
        return sum;
      }

      const secret = 42;
      """
    When it is skeletonized as typescript
    Then the fidelity is heuristic
    And every emitted non-marker line is verbatim from the source
    And the skeleton contains "export function add(a: number, b: number): number"
    And the skeleton does not contain "const sum = a + b"

  Scenario: Interfaces, types and imports are preserved
    Given the TypeScript source:
      """
      import { Foo } from "./foo";

      export interface User {
        id: string;
        name: string;
      }

      export type Id = string;

      class Service {
        constructor(private db: Db) {}
        run(): void {
          this.db.query();
        }
      }
      """
    When it is skeletonized as typescript
    Then the skeleton contains "import { Foo } from"
    And the skeleton contains "export interface User"
    And the skeleton contains "export type Id = string"
    And the skeleton contains "class Service"
    And every emitted non-marker line is verbatim from the source

  Scenario: A file with no recognisable declarations still emits only verbatim lines
    Given the TypeScript source:
      """
      const x = 1;
      let y = 2;
      doThing(x, y);
      """
    When it is skeletonized as typescript
    Then every emitted non-marker line is verbatim from the source
