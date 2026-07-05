Feature: Locating Claude Code transcripts for a repo
  As the harness compacting the conversation chain
  I want to find the transcript files for a repo by its path slug
  So that only that repo's sessions are compacted into its read-view

  Scenario: The slug replaces non-alphanumeric runs with dashes
    Given the repo path "/Users/x/async_token_prepper"
    When the slug is computed
    Then the slug is "-Users-x-async-token-prepper"

  Scenario: Transcripts under the slug dir are found
    Given a fixture projects dir with a transcript for "/tmp/atp-loc-demo"
    When transcripts are located for "/tmp/atp-loc-demo"
    Then one transcript file is found

  Scenario: A repo with no transcript dir returns none
    Given a fixture projects dir with a transcript for "/tmp/atp-loc-demo"
    When transcripts are located for "/tmp/atp-no-such-repo"
    Then no transcript files are found
