Feature: MCP consumption surface
  As a coding agent
  I want to read the compacted view over MCP with staleness and fidelity metadata
  So that I know how much to trust each skeleton and when to fall back to the real file

  Scenario: initialize returns server info and protocol version
    Given a materialized read-view
    When the MCP request "initialize" is handled
    Then the response has a result
    And the result names the server "async_token_prepper"

  Scenario: tools/list advertises the read-view tools
    Given a materialized read-view
    When the MCP request "tools/list" is handled
    Then the result lists a tool named "read_view"
    And the result lists a tool named "get_manifest"

  Scenario: read_view returns the skeleton with fidelity and source sha
    Given a materialized read-view
    When the tool "read_view" is called for "lib/demo.ex"
    Then the tool result includes the fidelity "exact"
    Then the tool result includes the correct source sha
    And the tool result content omits function bodies

  Scenario: reading a path not in the view returns a tool error
    Given a materialized read-view
    When the tool "read_view" is called for "lib/does_not_exist.ex"
    Then the response has an error

  Scenario: an unknown method returns method-not-found
    Given a materialized read-view
    When the MCP request "nonsense/method" is handled
    Then the response error code is -32601
