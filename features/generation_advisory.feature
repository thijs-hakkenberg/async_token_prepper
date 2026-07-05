Feature: Advisory prose and transcript compaction wired into generation
  As the harness under the faithful-plus-advisory profile
  I want the local model actually invoked during a generation
  So that views carry gated advisory prose and conversations are compacted

  Scenario: Under the faithful profile no advisory prose is added
    Given a seeded repo under profile "faithful"
    When a generation runs with a stub model returning prose "should not appear"
    Then no view contains an advisory block

  Scenario: Under the advisory profile with a healthy model, prose is appended
    Given a seeded repo under profile "faithful_plus_advisory"
    When a generation runs with a stub model returning prose "Provides a demo module."
    Then some view contains an advisory block
    And the advisory block is clearly labelled LLM-generated
    And the deterministic skeleton is still present

  Scenario: Under the advisory profile with a degraded model, prose is skipped
    Given a seeded repo under profile "faithful_plus_advisory"
    When a generation runs with health degraded
    Then no view contains an advisory block

  Scenario: Transcripts for the repo are compacted into the conversations dir
    Given a seeded repo under profile "faithful" with a transcript in a fixture projects dir
    When a generation runs compacting transcripts
    Then a conversation digest is produced
    And the digest contains the ground truth section
    And the manifest lists the conversation
