Feature: Language detection
  As the compaction pipeline
  I want to detect a file's language from its path and contents
  So that the right skeletonizer is chosen

  Scenario Outline: Detection by extension
    Given a file named "<path>"
    When language detection runs
    Then the language is <language>

    Examples:
      | path              | language   |
      | lib/foo.ex        | elixir     |
      | lib/foo.exs       | elixir     |
      | src/app.ts        | typescript |
      | src/app.tsx       | typescript |
      | src/app.js        | typescript |
      | README.md         | markdown   |
      | notes.txt         | prose      |
      | data.bin          | unknown    |

  Scenario: An unknown extension falls back to unknown
    Given a file named "mystery.qqq"
    When language detection runs
    Then the language is unknown
