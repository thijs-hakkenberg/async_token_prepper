Feature: Deterministic prose reduction
  As the harness
  I want to reduce Markdown docs to an outline plus the lede of each section
  So that an LLM gets the structure and gist without the full body — faithfully

  All kept text is verbatim from the source; the reducer only selects and drops.

  # Markdown headings start with "#", which the Gherkin parser treats as a
  # comment inside doc-strings, so these scenarios read the source from a
  # fixture file rather than an inline doc-string.

  Scenario: Headings are kept and each section keeps its first sentence
    Given the Markdown fixture "sample_doc.md"
    When it is reduced as markdown
    Then the reduction contains "# Title"
    And the reduction contains "## Section A"
    And the reduction contains "## Section B"
    And the reduction contains "Intro sentence one."
    And the reduction does not contain "Intro sentence two that is dropped"
    And the reduction does not contain "Second A sentence dropped"

  Scenario: The reduction is never larger than the source
    Given the Markdown fixture "sample_doc.md"
    When it is reduced as markdown
    Then the reduction is no longer than the source
