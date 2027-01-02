Feature: No direct message banner over the thread being read (#1362)
  When a member is already reading a direct message thread, a new message
  in that thread shows in the thread. A banner dropping down over it is
  noise. A message for a different thread still shows the banner.

  Scenario: A new message in the thread on screen does not show a banner
    Given a signed-in member has a direct message thread open
    Then a new message in that thread is recognised as belonging to the open thread

  Scenario: A new message in another thread still shows a banner
    Given a signed-in member has a direct message thread open
    Then a new message in a different thread is not treated as the open thread

  Scenario: Opening a thread marks it as on screen, and going back clears it
    Given a signed-in member is on the direct messages list
    When the member opens a thread
    Then that thread is marked as on screen
    When the member goes back to the list
    Then no thread is marked as on screen
