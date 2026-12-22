# Implementation Plan: Settings and Reminders Are Never Lost Silently

**Branch**: `050-review-findings-sweep` | **Date**: 2026-12-22 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/050-review-findings-sweep/spec.md`, brainstorm 51 (batch 1)

## Summary

Settings stops writing its whole draft over `config.json`. A pure three-way merge (`ConfigurationMerge`) combines what the window changed with what the file holds, and `ConfigStore.applySettings` reads, merges, checks and writes in one step under its lock. A core value `SettingsSession` holds the window's draft, starting point and waiting undo steps, so `SettingsView` only binds and forwards. The store learns three more things: a broken file is read again whatever its date, a symbolic link is followed, and it knows when it runs on the placeholder configuration.

The trackers change locally: the threshold tracker re-baselines Claude windows that move earlier, the reset ticket tracker records a step on acceptance instead of on emission, and the coordinator discards budget observations when the sources of records change. Threshold and credential trackers hand out log notes for silent decisions, next to their events.

## Global Constraints

- Build and test only through the Makefile (constitution IV): `make test`, `make test-release`, `make app`, `make app-demo`.
- Tests first; logic in `UsageCore` (constitution II). `Sources/AgentTacho` only calls it.
- Doc comments cite `spec 050 FR-xxx`. No em dash or en dash anywhere. Conventional Commits.
- Nothing is pushed, released or posted.

## Technical Context

**Language/Version**: Swift 6 toolchain, tools version 5.10 (`Package.swift`)

**Primary Dependencies**: Foundation in `UsageCore`; SwiftUI, UserNotifications and ServiceManagement in the app target. No new dependency.

**Storage**: `~/.config/agenttacho/config.json` (no new key), `UserDefaults` key `freeResetNotices` (format unchanged)

**Testing**: Swift Testing (`import Testing`), run by `make test`

**Target Platform**: macOS 14+

**Project Type**: desktop app (menu bar) with a core library

**Performance Goals**: applying a Settings change reads one small file more than today; a refresh does not read the file unless its date changed or the last read failed

**Constraints**: the store's lock is held only for one read, merge and write; no blocking of the main thread beyond today's save

**Scale/Scope**: 4 new core files, about 10 changed files, 9 findings

## Constitution Check

| Principle | Status | Notes |
|---|---|---|
| I. Issue first, AI welcome, specs recommended | Pass | Maintainer's decision of 2026-12-22, this spec |
| II. Test-first, logic in UsageCore | Pass | Merge, session, store, trackers and log texts are core code with tests first. The app target keeps wiring only. |
| III. Read-only, private by default | Pass | No agent file is written, no request changes, no credential is touched. README "Security and privacy" stays true. Log additions name keys and ids, never values or credential data (FR-021). |
| IV. One build entry point | Pass | No build change |
| V. Screenshots and website follow the UI | Pass | See below |

Re-checked after the design phase: unchanged.

## Screenshots and website

No visible UI change: Settings, bar and dropdown look the same. Only the text of the existing "Not applied" line differs, and only when `config.json` cannot be read; no shot shows that state.

## Project Structure

### Documentation (this feature)

```text
specs/050-review-findings-sweep/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── settings-merge.md
│   └── log-lines.md
├── checklists/requirements.md
└── tasks.md
```

### Source Code (repository root)

```text
Sources/UsageCore/Config/
├── ConfigurationMerge.swift      # new: three-way merge, field list, placeholder rule
├── SettingsSession.swift         # new: draft, starting point, undo steps, take-over
├── ConfigurationLogText.swift    # new: save, conflict, not reverted and reload lines
├── RecordSources.swift           # new: what decides which records count (FR-010)
├── ConfigStore.swift             # applySettings, forced read, links, placeholder, reload note
├── Configuration.swift           # lenient switches (FR-008)
└── Arrangement.swift             # relative order comparison used by the merge
Sources/UsageCore/Pace/ObservationLog.swift                    # parameter renamed
Sources/UsageCore/Snapshot/RefreshCoordinator.swift            # source changes, "no data" lines
Sources/UsageCore/Notifications/ThresholdTracker.swift         # earlier window end, notes
Sources/UsageCore/Notifications/CredentialAlertTracker.swift   # notes
Sources/UsageCore/Notifications/ResetTicketExpiryTracker.swift # record on acceptance
Sources/UsageCore/Notifications/ResetTicketExpiry.swift        # outcome, drop event
Sources/UsageCore/Notifications/PendingNotificationQueue.swift # drop waiting reminders
Sources/AgentTacho/{App,SettingsView,NotificationPresenter}.swift  # wiring
Tests/UsageCoreTests/{ConfigurationMerge,SettingsSession,RecordSources,ConfigurationLogText}Tests.swift  # new
Tests/UsageCoreTests/{ConfigStore,Configuration,RefreshCoordinator,ObservationLog,ThresholdTracker,CredentialAlertTracker,ResetTicketExpiryTracker,ResetTicketNoToken,PendingNotificationQueue,BarLayout}Tests.swift
docs/configuration.md             # the five keys, editing by hand while Settings is used
specs/{008,011,012,014,015,017,027,033,043,044,046}-*/spec.md  # amendment notes (FR-023)
brainstorm/idea-inbox.md          # the nine findings leave the inbox
```

**Structure Decision**: the existing layout. New files only where a new pure type appears; `Configuration.swift` (2,284 lines) does not grow beyond the shared switch decoder.

## Implementation Order

1. Lenient switches (independent, small).
2. Merge, then store, then session, then app wiring (User Story 1).
3. Record sources, threshold tracker, reminder tracker with presenter (User Story 2).
4. Log lines that are not part of 2 and 3 (User Story 3).
5. Documentation, amendment notes, inbox, full test runs and both app builds.

User Stories 2 and 3 do not depend on User Story 1, except for the placeholder flag (reminder record) and the reload line, which live in the store.

## Complexity Tracking

No violations.
