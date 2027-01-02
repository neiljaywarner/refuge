Feature: Space reflections counter matches the posts in the feed (#1364)
  The "Gathered in peace - N reflections shared" banner could show a
  higher number than the posts in the space. It counted every stored
  post, including demo posts a signed-in member does not see and test
  posts the feed hides, and it was read once when the space opened.

  Scenario: A signed-in member sees a counter equal to the posts in Weekly Study
    Given Weekly Study has 2 member reflections, 2 demo reflections, and 1 test reflection
    And I am signed in
    When I open Weekly Study
    Then the feed shows 2 reflections
    And the banner says "2 reflections shared"

  Scenario: A guest sees a counter equal to the posts in Weekly Study
    Given Weekly Study has 2 member reflections, 2 demo reflections, and 1 test reflection
    And I am a guest
    When I open Weekly Study
    Then the feed shows 4 reflections
    And the banner says "4 reflections shared"

  Scenario: A new reflection in the space updates the counter
    Given Weekly Study has 2 member reflections, 2 demo reflections, and 1 test reflection
    And I am signed in
    And I have opened Weekly Study
    When a member shares a new reflection in Weekly Study
    Then the feed shows 3 reflections
    And the banner says "3 reflections shared"
