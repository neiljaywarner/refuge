# Issue #1256 (Part of #1195) — Dual-backend dark-box parity gate

Feature: Dual-backend dark-box parity across legacy and PowerSync adapters
  Identical user journeys run through RefugeApp against both BackendMode
  adapters without reading private notifier internals.

  Scenario Outline: Space switching, reflection publishing, and care reactions match
    Given RefugeApp is booted with backend "<backend>"
    When the member switches to Weekly Study and back to Prayer Sanctuary
    And publishes a new reflection and increments a care reaction
    Then the new reflection and incremented reaction count are visible

    Examples:
      | backend   |
      | firestore |
      | powersync |

  Scenario Outline: Feature voting sheet updates tallies identically
    Given RefugeApp is booted with backend "<backend>"
    When the member opens Vote & Feedback and taps a roadmap item vote
    Then the roadmap items and updated vote state appear identically

    Examples:
      | backend   |
      | firestore |
      | powersync |
