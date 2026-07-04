Feature: Advisory semantic pass and report gating
  As the harness under the faithful-plus-advisory profile
  I want the LLM summary to be validated and gated
  So that a fabricated, empty, or truncated summary is never rendered as ground truth

  Scenario: A valid model summary is parsed, validated and rendered as advisory
    Given deterministic facts for a session
    And the model returns a valid JSON summary
    When the semantic pass runs
    Then a summary is produced
    And the rendered report contains the ground truth section
    And the rendered report contains the advisory section

  Scenario: A truncated model response is skipped
    Given deterministic facts for a session
    And the model returns a truncated response
    When the semantic pass runs
    Then the semantic pass is skipped
    And the rendered report has no advisory section

  Scenario: A zero-token completion means the model never ran and is skipped
    Given deterministic facts for a session
    And the model returns a zero-token completion
    When the semantic pass runs
    Then the semantic pass is skipped

  Scenario: Non-JSON prose is skipped rather than fabricated
    Given deterministic facts for a session
    And the model returns prose that is not JSON
    When the semantic pass runs
    Then the semantic pass is skipped
