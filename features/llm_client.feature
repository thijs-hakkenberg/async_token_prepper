Feature: Local LLM client gating
  As the harness talking to a local Ollama model
  I want the client to detect the known failure modes
  So that a non-run or truncated model never poisons the read-view

  Scenario: A normal completion returns content and token counts
    Given a fake Ollama that returns a normal completion
    When the client sends a chat request
    Then the client returns a completion
    And the completion content is not empty
    And the completion is not truncated

  Scenario: The client resolves model and endpoint from Config.Store defaults
    Given a fake Ollama that returns a normal completion
    When the client sends a chat request using only config defaults
    Then the client returns a completion
    And the request used the default gemma coder model

  Scenario: A zero-token response means the model never ran
    Given a fake Ollama that returns a zero-token response
    When the client sends a chat request
    Then the client returns a model-did-not-run error

  Scenario: Completion pinned at max_tokens is flagged truncated
    Given a fake Ollama that returns completion tokens equal to the max
    When the client sends a chat request with max tokens 64
    Then the completion is truncated

  Scenario: A length finish reason is flagged truncated
    Given a fake Ollama that returns a length finish reason
    When the client sends a chat request
    Then the completion is truncated

  Scenario: The health gate flips to degraded when the probe fails
    Given a health gate whose model errors
    When the health probe runs
    Then the health status is degraded

  Scenario: The health gate is ok when the probe returns valid content
    Given a health gate whose model returns valid content
    When the health probe runs
    Then the health status is ok
