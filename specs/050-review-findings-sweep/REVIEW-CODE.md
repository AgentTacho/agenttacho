# Code Review: Settings and Reminders Are Never Lost Silently

**Spec:** [spec.md](spec.md) | **Date:** 2026-12-22 | **Compliance: 100%** (after the fixes)

| Checked | Met |
|---|---|
| Functional requirements | 23 of 23 |
| Edge cases | 16 of 16 (two are accepted timing gaps without a test) |
| Success criteria | 8 of 8 (SC-008 by reading, the app was not started) |

The first pass found every requirement implemented. The deep review then found small deviations from three of them, all fixed: FR-010 (a directory that is read anyway counted as a change), FR-019 (a wrong reason in the log) and FR-022 (one log text worded in the app target). The spec has no Constants section. The code to requirement table and every finding are in [review-findings.md](review-findings.md).

**Beyond the spec:** one log line when a refused change is lost because the Settings window closes (FINDING-11). It is in [contracts/log-lines.md](contracts/log-lines.md); the spec does not ask for it.

## Code Review Guide

Where to look first:

1. `Sources/UsageCore/Config/ConfigStore.swift`, `applySettings` and `loadLocked`: the only path from the Settings window to the file, and what counts as broken, missing or unchanged.
2. `Sources/UsageCore/Config/ConfigurationMerge.swift`: who wins, per setting and per entry, and how the saved order of the bar is combined.
3. `Sources/UsageCore/Config/SettingsSession.swift` with `Sources/AgentTacho/SettingsView.swift`: what the window holds while an edit or an undo waits.
4. `Sources/UsageCore/Notifications/ResetTicketExpiryTracker.swift` with `Sources/AgentTacho/NotificationPresenter.swift`: a reminder is recorded on acceptance only.
5. `Sources/UsageCore/Notifications/ThresholdTracker.swift`, `case .older`: Claude and Codex differ on purpose.

Worth trying by hand, because no test covers it: closing and reopening the Settings window with a refused edit and then using Undo, repairing a broken file while "Not applied" is shown, and answering the notification prompt late.

## Deep Review Report

**Gate: PASS** after 2 fix rounds (0 Critical, 0 Important remaining).

| Severity | Found | Fixed | Remaining |
|---|---:|---:|---:|
| Critical | 0 | 0 | 0 |
| Important | 1 | 1 | 0 |
| Minor | 16 | 16 | 0 |
| Notable | 3 | 2 | 1 |

**Review agents:** correctness (2 Minor, 1 Notable), architecture and idioms (7 Minor, 1 Notable), security (none), production readiness (1 Minor), test quality (1 Important, 3 Minor, 1 Notable), and a fresh agent that re-reviewed the fixes (3 Minor, all in the first fix round). Goal Alignment was skipped because there is no pull request. CodeRabbit, Codex and Copilot were skipped (`--no-external`); no code left this Mac.

**Data loss paths:** two agents independently traced hand edits, Settings changes, undos, headline clicks and refreshes against broken, missing, unreadable and linked files. Neither found a sequence that loses a hand edit, a Settings change or a broken file against the spec.

**Changed test expectations:** each one is required by FR-008, FR-010, FR-012 or FR-014.

**Key fixes:**

1. **Important:** a test for a Claude window end that moves by up to 120 seconds; without it a dropped notification would have gone unnoticed (FR-012).
2. The log names a directory change only when there was one (FR-019).
3. Directories that are read anyway no longer discard burn rate observations (FR-010).
4. Undo is taken back by one shared function, the merge is internal, and the core decides which log lines a save leaves (FR-022).
5. Tests for a file that becomes unreadable, a folder that cannot be searched, and all 21 top-level settings of SC-001 in a real file.

**Open (Notable):** a refused edit that waits is also applied when the user moves the broken file away, because the next refresh writes a new one from the last valid configuration. Nothing is lost, but the spec does not decide this case. It is in `brainstorm/idea-inbox.md`.

**Tests:** 3,220 functional tests, 267 release script tests and both app builds pass on the final code. `make test` as a whole did not pass on it: one of ten wall-clock tests exceeded its limit under heavy load from other programs. The same test also failed on unchanged `main`, and this branch does not touch the code it measures. After the review, at normal load, the whole `make test` passed on the final code (3,230 tests), and eight alternating runs each gave the same median for that test: 30.7 ms on `main`, 30.0 ms on this branch (limit 50 ms).
