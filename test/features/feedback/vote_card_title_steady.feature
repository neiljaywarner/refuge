Feature: Vote card title stays single and steady on upvote (#1363)
  On Belong Roadmap & Feedback, tapping the upvote thumb made the card
  title look duplicated and overlapping in a grey box for a split second.
  The vote button's tooltip repeated the card title and appeared over the
  title when the pointer was on the thumb.

  Scenario: Hovering the upvote thumb does not repeat the card title
    Given the Vote on Features list is open
    When I hover the upvote thumb for "Actually Autistic Events Calendar"
    Then "Actually Autistic Events Calendar" appears once on screen

  Scenario: Upvoting keeps the card title single while the count goes up
    Given the Vote on Features list is open
    When I hover the upvote thumb for "Actually Autistic Events Calendar"
    And I tap the upvote thumb
    Then "Actually Autistic Events Calendar" appears once on screen
    And the vote count for "Actually Autistic Events Calendar" went up by one

  Scenario: The upvote thumb still tells screen readers which feature it votes for
    Given the Vote on Features list is open
    Then the upvote thumb for "Actually Autistic Events Calendar" has the label "Vote for Actually Autistic Events Calendar"
