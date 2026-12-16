# Tasks: Most Severe Window and Reset Countdown

## Setup and foundations

Use the existing UsageCore and AgentTacho targets. Establish the test-first workflow within each story so every completed task leaves the test suite runnable.

## User Story 1 - Show the window that needs attention

- [x] T001 [US1] Write selection regression tests in `Tests/UsageCoreTests/HeadlineWindowTests.swift` and update cross-window expectations in `Tests/UsageCoreTests/BarLayoutTests.swift`. Implement shared ranked selection and preferred row identity in `Sources/UsageCore/Bar/HeadlineWindow.swift`, `Sources/UsageCore/Bar/LevelThresholds.swift` and `Sources/UsageCore/Bar/BarLayout.swift` (FR-001 to FR-004, FR-010). Cover normal fallback, ties, expired and absent windows, duplicate Codex names, actual usage and both directions.
- [x] T002 [US1] Render preferred and shown windows from the same resolver in `Sources/AgentTacho/DropdownView.swift`. Keep the dot and click storage tied to preference. Explain the override in the header and distinguish both selections for VoiceOver (FR-004, FR-005).

Independent test: cross a threshold, confirm the header and bar switch, click another preference, then remove the threshold condition and verify the preference takes effect.

## User Story 2 - See when work can resume

- [x] T003 [US2] Add failing tests in `Tests/UsageCoreTests/ResetCountdownTests.swift`, then implement countdown display, language, staleness and next change date in `Sources/UsageCore/Bar/ResetCountdown.swift`, `Sources/UsageCore/Bar/BarLayout.swift` and `Sources/UsageCore/Bar/BarPresentation.swift` (FR-006 to FR-008). Test 47m, 2h 14m, 3d 4h, exact boundaries, sub-minute values, 99.5% and a below-100% reached Codex flag.
- [x] T004 [US2] Use the next change date to own a cancellable presentation task in `Sources/AgentTacho/App.swift`, and share that date with subscription sections in `Sources/AgentTacho/DropdownView.swift` (FR-004, FR-008). Verify reset and next-window fallback from one unchanged snapshot.

Independent test: a reached window counts down, stale data preserves the countdown, and an exact deadline reselects the headline without a refresh.

## User Story 3 - Choose percentage display at the limit

- [x] T005 [US3] Test legacy decode, explicit off, reset to defaults and rendering with the checkbox off in `Tests/UsageCoreTests/ConfigurationTests.swift` and `Tests/UsageCoreTests/ResetCountdownTests.swift`. Wire `showResetCountdown` through `Sources/UsageCore/Config/Configuration.swift`, `Sources/UsageCore/Bar/BarLayout.swift`, and `Sources/AgentTacho/MenuBarSettingsTab.swift` (FR-009). Verify the preview reflects the draft independently of the live setting.

Independent test: open Menu Bar Settings with a real limit in view. Toggle off and on, then save and reopen Settings.

## Cross-cutting work

- [x] T006 Write scenario coverage in `Tests/DemoModeTests/DefaultScenarioTests.swift`, then provide demo override and countdown readings in `Resources/demo/default.json` and expose coverage through `Sources/DemoMode/ScenarioCoverage.swift` (FR-011).
- [x] T007 [P] Document behavior in `docs/usage.md`, `docs/configuration.md` and the existing specs 007, 012, 027 and 030. Prepare the existing site card copy and add its candidate in `site/src/data/features.ts` and `site/docs/card-candidates.md` (FR-011).
- [x] T008 Run `make test`, `make test-release` and `make app-demo` from the app worktree. Run the website checks for the site copy. Record screenshot capture, review and linking in the publication checklist in `plan.md`.

## Dependencies and interfaces

- T001 establishes the shared resolution for T002 and T003. T003 supplies the next date for T004. T005 connects the draft preference to that same display, and T006 tests the integrated demo. T007 can proceed independently of the UI wiring. Run T008 last.
- `HeadlineWindow` resolves a `SubscriptionHeadline` with preferred and shown windows, the shown level and header presentation. Preferred row lookup remains based on the existing identity helpers. The Codex presentation retains the selected index.
- `BarLayout.segments(snapshot:configuration:now:)` takes an optional presentation date. A `BarItem` reports its reset deadline when displaying a countdown, and `BarLayout.nextCountdownUpdate(items:now:)` supplies the shared tick.
- `Configuration.showResetCountdown` is a Boolean with default true. The checkbox binds to the draft while live layout uses the applied configuration.
