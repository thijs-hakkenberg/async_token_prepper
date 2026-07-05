Feature: Grammar-accurate TypeScript skeletonization (tree-sitter)
  As the harness with a tree-sitter NIF
  I want grammar-accurate TS extraction that the regex extractor could not do
  So that multiline signatures, generics, arrow consts and overloads are captured — still verbatim

  The faithfulness contract holds at token level: every emitted signature line,
  trimmed, is a trimmed line of the source. Tree-sitter chooses WHERE to cut;
  it never rewrites tokens. Bodies are elided behind a marker.

  Scenario: A multiline method signature is captured whole and its body elided
    Given the TypeScript source:
      """
      export class Service {
        async run(
          id: string,
          opts?: RunOpts
        ): Promise<Result> {
          return this.db.fetch(id);
        }
      }
      """
    When it is skeletonized with tree-sitter
    Then the fidelity is exact
    And the skeleton contains "async run("
    And the skeleton contains "opts?: RunOpts"
    And the skeleton contains "): Promise<Result>"
    And the skeleton does not contain "this.db.fetch(id)"
    And every emitted signature line is verbatim from the source

  Scenario: Interface members and generics are preserved
    Given the TypeScript source:
      """
      export interface Repo<T extends Entity> {
        find(id: string): Promise<T | null>;
        save(entity: T): Promise<void>;
      }
      """
    When it is skeletonized with tree-sitter
    Then the skeleton contains "export interface Repo<T extends Entity>"
    And the skeleton contains "find(id: string): Promise<T | null>"
    And the skeleton contains "save(entity: T): Promise<void>"

  Scenario: An arrow-function const keeps its signature and elides the body
    Given the TypeScript source:
      """
      export const handler = async (req: Request): Promise<void> => {
        await process(req);
      };
      """
    When it is skeletonized with tree-sitter
    Then the skeleton contains "export const handler = async (req: Request): Promise<void> =>"
    And the skeleton does not contain "await process(req)"

  Scenario: Function overloads are all kept
    Given the TypeScript source:
      """
      export function parse(x: string): string;
      export function parse(x: number): number;
      export function parse(x: any): any {
        return x;
      }
      """
    When it is skeletonized with tree-sitter
    Then the skeleton contains "export function parse(x: string): string"
    And the skeleton contains "export function parse(x: number): number"
    And the skeleton does not contain "return x"

  Scenario: A brace inside a string does not confuse extraction
    Given the TypeScript source:
      """
      export function tpl(): string {
        return "a { b } c";
      }
      """
    When it is skeletonized with tree-sitter
    Then the skeleton contains "export function tpl(): string"
    And the skeleton does not contain "a { b } c"
