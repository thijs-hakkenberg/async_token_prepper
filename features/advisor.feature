Feature: Gated advisory prose from the local model
  As the harness under the faithful-plus-advisory profile
  I want short advisory summaries that are gated on model health
  So that a non-run or truncated model never lands prose in a view

  Scenario: A normal completion yields advisory prose
    Given the model returns advisory prose "Handles user auth via JWT."
    When an advisory summary is requested for a module
    Then advisory prose is produced
    And the advisory prose is "Handles user auth via JWT."

  Scenario: A zero-token completion is skipped
    Given the model returns a zero-token completion
    When an advisory summary is requested for a module
    Then the advisory is skipped

  Scenario: A truncated completion is skipped
    Given the model returns a truncated completion
    When an advisory summary is requested for a doc
    Then the advisory is skipped

  Scenario: An empty completion is skipped
    Given the model returns empty content
    When an advisory summary is requested for a doc
    Then the advisory is skipped
