# Issue #1256 (Part of #1195) — Dual-backend dark-box parity gate

Feature: Dual-backend dark-box parity across Firestore and PowerSync SQLite stacks
  Identical user journeys run through RefugeApp against two distinct backend
  configurations without reading private notifier internals.

  Scenario Outline: Space switching, reflection publishing, and care reactions match
    Given RefugeApp is booted with backend "<backend>"
    When the member switches to Weekly Study and back to Prayer Sanctuary
    And publishes a new reflection and increments a care reaction
    Then the new reflection and incremented reaction count are visible

    Examples:
      | backend          |
      | firestore        |
      | powersync_sqlite |

  Scenario Outline: Saved Posts persist across restart with matching checksum
    Given RefugeApp is booted with backend "<backend>"
    When the member saves reflection "1"
    And the app restarts against the same backing store
    Then reflection "1" remains saved with savedCount 1

    Examples:
      | backend          |
      | firestore        |
      | powersync_sqlite |

  Scenario Outline: Feature voting updates tallies identically and PowerSync handles HTTP 403
    Given RefugeApp is booted with backend "<backend>"
    When the member opens Vote & Feedback and taps a roadmap item vote
    Then the roadmap item vote count increments from 0 to 1
    And on powersync_sqlite a queued ps_crud row drains with onUploadRejected on HTTP 403

    Examples:
      | backend          |
      | firestore        |
      | powersync_sqlite |

  Scenario Outline: Direct Messages and Member Directory render without errors
    Given RefugeApp is booted with backend "<backend>"
    When the member opens the Messages tab and Search tab
    Then each view renders cleanly with zero ErrorWidget or uncaught exceptions

    Examples:
      | backend          |
      | firestore        |
      | powersync_sqlite |
