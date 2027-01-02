Feature: Incoming direct messages appear in an open thread (#1361)
  Belong 1.0 shows a new direct message in the open thread right away.
  Belong 1.1 loaded the threads once, so the recipient saw a notification
  but the open thread only showed the new message after a page reload.

  Scenario: A message sent while the recipient has the thread open appears without a reload
    Given a signed-in member has a direct message thread open
    When the other member sends "See you at the quiet table."
    Then "See you at the quiet table." appears in the open thread without a reload

  Scenario: A second incoming message also appears in the open thread
    Given a signed-in member has a direct message thread open
    When the other member sends "See you at the quiet table."
    And the other member sends "I saved you a seat."
    Then "I saved you a seat." appears in the open thread without a reload
    And "See you at the quiet table." appears once in the open thread

  Scenario: A reply sent from the open thread is not shown twice when the thread updates
    Given a signed-in member has a direct message thread open
    When I reply "Thank you, see you there."
    And the store echoes my reply under its stored id
    And the other member sends "See you at the quiet table."
    Then "Thank you, see you there." appears once in the open thread
    And "See you at the quiet table." appears in the open thread without a reload

  Scenario: Signing out clears the private thread that was open
    Given a signed-in member has a direct message thread open
    When the member signs out
    Then the private conversation is no longer shown

  Scenario: Switching accounts shows only the new account's conversations
    Given a signed-in member has a direct message thread open
    When a different member who is not in that conversation signs in
    Then the private conversation is no longer shown
