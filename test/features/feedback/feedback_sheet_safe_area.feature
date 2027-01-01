Feature: Feedback sheet clears the Android navigation bar
  The Vote on Features sheet should sit above the system navigation bar.
  The home bottom bar should keep a single gap, not two.

  Scenario: The feedback sheet clears the navigation bar
    Given a member opens Vote on Features with bottom padding {0}, view padding {48}, and keyboard {0}
    Then the Vote on Features sheet is visible
    And the sheet sits above the {48} pixel navigation bar
    And the list inside the sheet keeps its own spacing

  Scenario: The feedback sheet is not padded twice
    Given a member opens Vote on Features with bottom padding {48}, view padding {48}, and keyboard {0}
    Then the Vote on Features sheet is visible
    And the sheet adds the navigation bar only once
    And the list inside the sheet keeps its own spacing

  Scenario: The keyboard replaces the navigation bar on the sheet
    Given a member opens Vote on Features with bottom padding {0}, view padding {48}, and keyboard {300}
    Then the Vote on Features sheet is visible
    And the sheet uses the {300} pixel keyboard space

  Scenario: The home bottom bar is not padded twice
    Given the home screen is shown with a {48} pixel system navigation bar
    Then Home and the bottom bar are visible
    And the page body does not add a second gap
    And the bottom bar clears the system bar once
