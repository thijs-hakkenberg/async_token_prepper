Feature: End-to-end compaction pipeline
  As the harness
  I want a source change to produce a faithful, manifested read-view generation
  So that the whole thesis works: the agent writes source, the harness maintains a read-view

  Scenario: A generation materializes skeletons and a manifest to the read-view
    Given a seeded repo with an Elixir file and a doc
    When a generation is run
    Then the read-view contains the Elixir file's skeleton
    And the read-view contains a manifest
    And the manifest reports the source sha
    And the manifest reports positive compression
    And the Elixir skeleton in the read-view omits function bodies

  Scenario: Re-running with no source change is a no-op
    Given a seeded repo with an Elixir file and a doc
    And a generation has been run
    When a generation is run again
    Then the generation is a no-op

  Scenario: A burst of change events debounces to a single generation
    Given a seeded repo with an Elixir file and a doc
    And the watcher debounce is short
    When five change events arrive in a burst
    And the debounce window passes
    Then exactly one generation was triggered
