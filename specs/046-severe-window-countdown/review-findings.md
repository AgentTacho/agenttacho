# Deep Review Findings

**Date** 2026-12-12

**Branch** `046-severe-window-countdown`

**Review gate** PASS

**Spec compliance** 11 of 11 functional requirements

## Spec compliance

| Requirements | Evidence |
| --- | --- |
| FR-001, FR-002, FR-003 | `HeadlineWindow` ranks effective Claude and Codex windows by level, reset and used percent. Tests exercise preference, stable ties, model limits, reached flags, absent resets, expired resets and provider deduplication. |
| FR-004, FR-005 | `BarLayout` and both dropdown sections use `SubscriptionHeadline`. The chosen row still drives the dot and the saved value. The header note and row text identify an override. |
| FR-006, FR-007, FR-008 | `ResetCountdown`, `BarPresentation` and `BarLayout.nextCountdownUpdate` cover short, adaptive and stale countdowns, spoken text, one shared minute tick and exact deadlines. `AppModel` schedules a display-only redraw. |
| FR-009 | `Configuration` defaults the setting on and persists an opt-out. The Menu Bar checkbox and preview use the draft configuration. |
| FR-010 | Account notifications still consume snapshots. Budgets, group thresholds and other account values keep their existing computation. The demo retains the expected alerts for both the plan and the budget. |
| FR-011 | Updated usage and config docs, amendments to specs 007, 012, 027 and 030, and coverage of the updated demo. Website copy and the card candidate are prepared in the site worktree. Desktop capture and PR linking are publication steps. |

## Internal review

| Perspective | Result |
| --- | --- |
| Correctness | Added coverage for fallback to another real limit without a known reset, shared scheduling and the matching default tag in the header. |
| Architecture | UsageCore owns ranking, level, language and deadlines. The UI binds controls and schedules the clock. |
| Security | Countdown and severity use existing observations. Configuration writes are limited to the explicit settings and row-choice actions. |
| Production readiness | Countdown tasks are cancellable, re-arm on relevant state changes and stop when no visible countdown has a future reset. |
| Test quality | Tests exercise both percentage directions, legacy configuration, exact expiration without refresh, stale wording, the preferred-row VoiceOver label and the demo frame used for screenshots. |

## Verification

- `make test` passed, including 2,838 UsageCore cases, 79 demo cases and 10 timing cases.
- `make test-release` passed all 267 cases.
- `make app-demo` built the signed demo and bundled the updated scenario.
- Site checks, build and all 18 tests passed. The updated copy rendered in local desktop and mobile Chrome layouts.
- The internal review perspectives ran sequentially in this session under the workspace's rule for Codex subagents.

## CodeRabbit review

CodeRabbit reviewed 12 changed source files with zero confirmed findings. Both unverified concerns were checked against the code.

- Codex windows are sorted from shortest to longest by `effectiveWindows(now:)` for every observation origin. Both the existing default and the new severe-window resolver use the last effective window when resolving the default.
- A nonfinite usage value supplies no threshold percentage to `LevelThresholds`. A reported reached flag still produces a critical level. Existing row tests cover both paths.
