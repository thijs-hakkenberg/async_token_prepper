Feature: Application boot and configuration
  As the harness operator
  I want the application to boot its always-on singletons and normalise config
  So that per-repo work has a consistent foundation and misconfiguration fails fast

  Scenario: The supervision tree boots the always-on singletons
    Given the async_token_prepper application is running
    Then the config store process is alive
    And the repo registry process is alive
    And the repo dynamic supervisor process is alive

  Scenario: Config defaults are applied when values are omitted
    Given a raw config with no explicit query settings
    When the config is normalised
    Then the query temperature is 0.0
    And the llm provider base url points at the local ollama endpoint

  Scenario: A repo entry is normalised into a struct with a read-view path
    Given a raw config with a repo "demo" at path "/tmp/atp-demo-src"
    When the config is normalised
    Then the repo "demo" has a read-view path outside the source tree

  Scenario: A read-view path inside the source tree is rejected
    Given a raw config whose read-view path is inside the watched repo
    When the config is normalised
    Then normalisation raises a feedback-loop error
