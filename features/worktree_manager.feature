Feature: Git worktree materialization
  As the harness maintaining a durable read-view
  I want to materialize compacted views onto a ctx/read-view branch in a separate worktree
  So that the agent's working tree is never touched and the view is diffable and inspectable

  Scenario: Bootstrap creates an orphan read-view worktree outside the source tree
    Given a fresh git repo with an initial commit
    When the worktree manager bootstraps
    Then the read-view worktree exists
    And the source repo is still on branch "main"
    And the source working tree is clean

  Scenario: Materializing commits the view labelled with the source sha
    Given a fresh git repo with an initial commit
    And the worktree manager has bootstrapped
    When a generation is materialized from the current source sha
    Then the read-view has a commit mentioning the source sha
    And the materialized view files are present

  Scenario: Materializing an unchanged tree makes no new commit
    Given a fresh git repo with an initial commit
    And the worktree manager has bootstrapped
    And a generation has been materialized
    When the same generation is materialized again
    Then no new read-view commit is created

  Scenario: A source-file change produces a new generation
    Given a fresh git repo with an initial commit
    And the worktree manager has bootstrapped
    And a generation has been materialized
    When the source changes and a new generation is materialized
    Then the read-view has two commits
