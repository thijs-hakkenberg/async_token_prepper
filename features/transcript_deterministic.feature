Feature: Deterministic transcript fact extraction
  As the harness compacting a conversation chain
  I want exact, no-LLM facts from a Claude Code transcript
  So that the conversation digest's ground-truth section is faithful and reproducible

  Scenario: Garbage and UI-noise lines are tolerated and dropped
    Given the transcript fixture "sample_transcript.jsonl" is parsed
    Then only user, assistant and system lines are kept

  Scenario: Tool calls are counted exactly
    Given the transcript fixture "sample_transcript.jsonl" is parsed
    When facts are extracted
    Then the tool "Bash" was called 2 times
    And the tool "Read" was called 1 times
    And the tool "Edit" was called 1 times
    And the tool "Write" was called 1 times

  Scenario: Files are categorised and a modified file is not also listed as read
    Given the transcript fixture "sample_transcript.jsonl" is parsed
    When facts are extracted
    Then the modified files include "lib/parser.ex"
    And the created files include "test/parser_test.exs"
    And the read files do not include "lib/parser.ex"

  Scenario: Token usage is summed exactly from the usage fields
    Given the transcript fixture "sample_transcript.jsonl" is parsed
    When facts are extracted
    Then the total input tokens are 960
    And the total output tokens are 165

  Scenario: An error is detected and marked resolved once tests pass
    Given the transcript fixture "sample_transcript.jsonl" is parsed
    When facts are extracted
    Then there is 1 error
    And the error is marked resolved

  Scenario: User prompts are captured verbatim
    Given the transcript fixture "sample_transcript.jsonl" is parsed
    When facts are extracted
    Then a user prompt mentions "input validation"
