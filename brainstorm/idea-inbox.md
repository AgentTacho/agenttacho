# Idea Inbox

Ideas from code reviews, research and use, for future brainstorming.

## Priorities

Rated on 2026-10-15 by usefulness for users that fits AgentTacho's minimal setup (few dependencies, small trust surface, little new UI). Five stars means do next.

Feature ideas:

| Rating | Entries |
|---|---|
| 5 | - |
| 4 | - |
| 3 | reset-notifications, activity-history (one calm tab only), more-providers-without-cookies |
| 2 | status-page-badges, cli-json-output, models-dev-price-import, universal-build, usage-history-chart, admin-api-org-spend |
| 1 | widget, threshold-hooks, settings-redo-support |
| with the next provider | provider-descriptor-abstraction |

Review findings worth fixing soon: the seven rated on 2026-10-15 moved to brainstorm 14 (fix-soon-batch). All other review findings: clean up only when touching that code.

Suggested next five: pick from the 3-star entries (explicit-group-management moved to brainstorm 08, keep-last-good-values to brainstorm 09, pace-forecast to brainstorm 10, credential notifications to brainstorm 11, colored-bar-levels to brainstorm 12, auto-update to brainstorm 13, adaptive-refresh to brainstorm 15).

### log-config-reloads

- **Source**: deep-review
- **Date**: 2026-10-13
- **Reference**: 001-agenttacho
- **Summary**: A successful reload of a hand-edited configuration leaves no trace in the diagnostic log.

> US3 scenario 4 promises pickup; the log cannot confirm it happened.

### credential-error-allow-list

- **Source**: deep-review
- **Date**: 2026-10-13
- **Reference**: 001-agenttacho
- **Summary**: The credential-read error path falls back to String(describing:); the no-token guarantee holds by Foundation's error formatting rather than by construction.

> An allow-list mapping plus a sentinel test would make FR-011a hold by design.

### keychain-presence-check

- **Source**: deep-review
- **Date**: 2026-10-13
- **Reference**: 001-agenttacho
- **Summary**: The first-launch presence check reads the full secret item to answer yes or no.

> A kSecReturnAttributes query answers presence without materializing the token.

### testable-bar-label

- **Source**: deep-review
- **Date**: 2026-10-13
- **Reference**: 001-agenttacho
- **Summary**: BarLabelBuilder implements FR-002, FR-003 and FR-005 as pure functions but lives in the untested app target.

> Moving it (minus the attributed-string rendering) into UsageCore would let the threshold-glyph and ordering rules be unit tested.

### single-window-reset-mechanism

- **Source**: deep-review
- **Date**: 2026-10-13
- **Reference**: 001-agenttacho
- **Summary**: The log index restarts itself on an earlier window start, and the coordinator's resetForEarlierWindow path does the same thing a second way; only the coordinator path logs it.

> One mechanism should remain, and the index should report the restart so the diagnostic log explains the full re-read.

### imported-prices-in-refresh-context

- **Source**: deep-review
- **Date**: 2026-10-13
- **Reference**: 002-price-import
- **Summary**: Imported prices reach SessionLogSource through an injected ImportedPriceStore instead of RefreshContext, so overrides and imports for one refresh are read at different moments from different owners.

> Carrying ImportedPrices in RefreshContext, filled by the coordinator, would match how configuration and overrides flow and let tests inject imports without a file.

### reprice-for-override-edits

- **Source**: deep-review
- **Date**: 2026-10-13
- **Reference**: 002-price-import
- **Summary**: Manual override edits still trigger a full refresh that calls the usage endpoint, while imports use the new reprice path.

> Detecting price-only configuration changes in saveConfiguration and calling requestReprice would keep rapid override edits off the rate-limited endpoint.

### price-import-service-in-core

- **Source**: deep-review
- **Date**: 2026-10-13
- **Reference**: 002-price-import
- **Summary**: Apply, remove and export orchestration (re-stamping importedAt, save failure handling, log lines, reprice trigger) lives in the untested app target.

> A small UsageCore service called by AppModel would make FR-021, FR-026, FR-033 and FR-023a testable end to end.

### imported-price-sanity-ceiling

- **Source**: deep-review
- **Date**: 2026-10-13
- **Reference**: 002-price-import
- **Summary**: LiteLLM prices are bounded below (non-negative) but not above; the preview is the only guard against an upstream mistake.

> Flagging values above a plausible ceiling (for example 1000 USD per million tokens) in the preview would make such mistakes stand out.

### decimal-precision-on-reload

- **Source**: deep-review
- **Date**: 2026-10-13
- **Reference**: 002-price-import
- **Summary**: PriceEntry decodes prices through Double, so a CSV value with more than about 15 significant digits is applied with one value now and a slightly different one after a relaunch.

> Rounding CSV values to 6 decimals like provider prices (FR-008), or decoding Decimal from the JSON text, would keep stored and in-memory values identical.

### single-window-resolver-source

- **Source**: deep-review
- **Date**: 2026-10-14
- **Reference**: 003-monthly-budget-period
- **Summary**: The coordinator resolves the weekly and collection windows with its injected WindowResolver, while the aggregator creates its own resolver for the monthly window.

> Passing the monthly window into `aggregate` would keep one source of truth if the resolver ever becomes configurable.

### window-kind-mapping-layer

- **Source**: deep-review
- **Date**: 2026-10-14
- **Reference**: 003-monthly-budget-period
- **Summary**: `BudgetPeriod.windowKind` makes the configuration model depend on the notification tracker's `WindowKind`.

> An extension in ThresholdTracker.swift would keep the config layer free of one consumer's keying scheme.

### injectable-calendar-provider

- **Source**: deep-review
- **Date**: 2026-10-14
- **Reference**: 003-monthly-budget-period
- **Summary**: The time zone path depends on the default `Calendar.autoupdatingCurrent` stored as a `let`, so no test can change the zone between two refreshes.

> A calendar provider read on each refresh would make a time zone move testable end to end in the coordinator.

### log-writes-through-diagnosticlog

- **Source**: deep-review
- **Date**: 2026-10-14
- **Reference**: 004-icon-labels-standalone-budgets
- **Summary**: The refresh log now writes full user-chosen names; DiagnosticLog.append escapes control characters, which is what keeps log forging out.

> Keep every log write going through DiagnosticLog.append so the mitigation is not lost.

### cache-picker-icon-images

- **Source**: deep-review
- **Date**: 2026-10-14
- **Reference**: 004-icon-labels-standalone-budgets
- **Summary**: pickerText builds a fresh NSImage per picker item on every settings re-render.

> A small main-actor cache keyed by icon and size would avoid repeated drawing and menu rebuilds.

### budget-group-stores-budgetsettings

- **Source**: deep-review
- **Date**: 2026-10-14
- **Reference**: 004-icon-labels-standalone-budgets
- **Summary**: BudgetGroup mirrors BudgetSettings field by field through a computed bridge.

> Storing BudgetSettings directly (flat JSON keys kept in the coder) would stop new budget fields from being silently dropped for groups.

### move-ui-defaults-into-usagecore

- **Source**: deep-review
- **Date**: 2026-10-14
- **Reference**: 004-icon-labels-standalone-budgets
- **Summary**: The budget summary string and the FR-013 creation defaults live in the untested app target.

> Moving them into UsageCore helpers would make the US2 text and FR-013 defaults testable.

### unified-rederive-policy

- **Source**: deep-review
- **Date**: 2026-10-14
- **Reference**: 006-multi-harness-usage
- **Summary**: LogIndex, OpenCodeSource and CodexSessionSource each handle "rules or prices changed" differently, and SourceOutput has overlapping .records and .recordBatch cases.

> One policy (store raw records, re-derive on fingerprint or price change) and one output case would avoid three implementations of every future fix.

### raw-line-retention

- **Source**: deep-review
- **Date**: 2026-10-14
- **Reference**: 006-multi-harness-usage
- **Summary**: Codex and OpenCode keep raw JSON per record only for custom markers, and OpenCode runs a live-id query on every refresh.

> Keeping raw text only when a custom marker exists, and a cheap deletion check first, would make memory and per-refresh work scale with changes rather than history.

### codex-fork-structural-signal

- **Source**: deep-review
- **Date**: 2026-10-14
- **Reference**: 006-multi-harness-usage
- **Summary**: The copied parent burst in forked Codex files is detected by time (1 s after the fork).

> A structural end marker, such as the child's own task_started, would remove the assumption that the child's first turn takes longer than a second.

### codex-fork-structural-marker

- **Source**: deep-review
- **Date**: 2026-10-14
- **Reference**: 006-multi-harness-usage
- **Summary**: Forked Codex subagent files start with a copy of the parent's token events; AgentTacho treats events stamped within about 1 s of the fork as copied history. This holds on all 38 observed forks (copies 1 to 2 ms after the fork, fastest real child turn 3.8 s), but it is a timing heuristic.

> If a Codex release writes a structural marker for the end of the copied history (or a fork offset in session_meta), switch the detection to it and drop the time gap.

### dmg-layout-single-source

- **Source**: deep-review
- **Date**: 2026-10-14
- **Reference**: 005-macos-distribution
- **Summary**: The DMG window size and icon positions are defined in both dmg-settings.py and render-dmg-backgrounds.swift.

> Changing the icon positions without re-rendering the committed backgrounds misaligns the drag arrow; a shared source or a back-reference comment would prevent it.

### codex-limits-actor-reentrancy

- **Source**: deep-review
- **Date**: 2026-10-14
- **Reference**: 007-codex-plan-limits
- **Summary**: CodexLimitsSource reads its gate state before awaiting the fetches and writes it after, so overlapping collect calls would interleave.

> Safe today because RefreshCoordinator serializes refreshes; a second caller would silently break it.

### shared-codex-rollout-scan

- **Source**: deep-review
- **Date**: 2026-10-14
- **Reference**: 007-codex-plan-limits
- **Summary**: CodexSessionSource and CodexLimitsSource both enumerate and parse the same rollout files on every refresh.

> Extracting the limit snapshot during the existing token parse would halve the I/O for long active sessions.

### drag-during-structural-debounce

- **Source**: deep-review
- **Date**: 2026-10-15
- **Reference**: 008-menu-bar-arrangement
- **Summary**: A drag in the Menu Bar tab that lands in the same 600 ms debounce as a structural edit to the same account is overridden by the FR-006/FR-007 placement.

> Unlikely through the UI, but the drop is lost silently; flushing the pending apply before a reorder would avoid it.

### arrangement-row-layering

- **Source**: deep-review
- **Date**: 2026-10-15
- **Reference**: 008-menu-bar-arrangement
- **Summary**: The Config layer depends on `ArrangementRow`, a settings-row type that lives under `Bar/` next to the bar layout.

> Inverted layering; moving `ArrangementRow` next to `EntryRef` or the show-in-bar accessors into `ArrangementEditor` would restore it.

### resolved-arrangement-property

- **Source**: deep-review
- **Date**: 2026-10-15
- **Reference**: 008-menu-bar-arrangement
- **Summary**: `x.asArrangement(x.arrangedEntries)` appears five times and `asArrangement` never uses `self`.

> A `resolvedArrangement` property would shrink the public API.

### menu-bar-tab-render-cost

- **Source**: deep-review
- **Date**: 2026-10-15
- **Reference**: 008-menu-bar-arrangement
- **Summary**: One body evaluation of the Menu Bar tab resolves `arrangedEntries` about five times, and every snapshot invalidates the whole list.

> Negligible at realistic sizes, but quadratic; computing the arrangement once per body and splitting the preview into its own view would fix it.

### bounded-stored-arrangement

- **Source**: deep-review
- **Date**: 2026-10-15
- **Reference**: 008-menu-bar-arrangement
- **Summary**: A hand-edited arrangement with many junk references is kept and walked on every render until the next structural edit.

> Only self-inflicted, since only the local user writes the file; truncating or deduplicating on decode would bound it.

### dropdown-order-unit-test

- **Source**: deep-review
- **Date**: 2026-10-15
- **Reference**: 008-menu-bar-arrangement
- **Summary**: Dropdown section order, Unassigned last (FR-003) and SC-001 are view-level only and have no unit test of their own.

> A UsageCore-level section list shared by the dropdown would make SC-001 testable.

### settings-redo-support

- **Source**: deep-review
- **Date**: 2026-10-15
- **Reference**: 008-menu-bar-arrangement
- **Summary**: Redo is never available in Settings because the undo closure registers no inverse step.

> Pre-existing; users may expect Cmd-Shift-Z after Cmd-Z.

### reset-notifications

- **Source**: codexbar-comparison
- **Date**: 2026-10-15
- **Reference**: https://github.com/steipete/CodexBar
- **Summary**: Optional notifications when a window resets.

> CodexBar has reset notifications (off by default). The credential part of this idea moved to brainstorm 11 (credential-notifications).

### status-page-badges

- **Source**: codexbar-comparison
- **Date**: 2026-10-15
- **Reference**: https://github.com/steipete/CodexBar
- **Summary**: Opt-in polling of the public Statuspage.io feeds of Anthropic and OpenAI, with a small overlay or note when an incident is open.

> Answers "is it me or them?" when a row turns stale. Public, unauthenticated endpoints, but new outbound requests: needs an opt-in and an update of the security statement. Medium impact, low effort.

### cli-json-output

- **Source**: codexbar-comparison
- **Date**: 2026-10-15
- **Reference**: https://github.com/steipete/CodexBar
- **Summary**: A small command line tool (`agenttacho usage --json`) that prints the current snapshot, for tmux, SketchyBar or scripts.

> CodexBar's ecosystem (KDE, GNOME, waybar, Stream Deck front ends) grew from its CLI and `serve` HTTP API. A CLI needs no network listener; a later HTTP API would need a loopback-only bind and a token. Medium impact, medium effort.

### models-dev-price-import

- **Source**: codexbar-comparison
- **Date**: 2026-10-15
- **Reference**: https://github.com/steipete/CodexBar
- **Summary**: Offer models.dev as another provider price import next to LiteLLM, through the existing explicit import with diff preview.

> CodexBar prices from models.dev (cached 24 h) plus a bundled fallback and a custom overlay. models.dev covers more vendors (Gemini, Kimi, ...). Keep AgentTacho's explicit import UX rather than silent auto-refresh. Medium impact, low effort.

### usage-history-chart

- **Source**: codexbar-comparison
- **Date**: 2026-10-15
- **Reference**: https://github.com/steipete/CodexBar
- **Summary**: Record subscription window percentages over time and show a burndown chart per window, next to the existing per-day trend.

> CodexBar records quota snapshots for a burndown with an even-use guide and a utilization history. Needs a small local history store with documented retention. Medium impact, medium effort.

### more-providers-without-cookies

- **Source**: codexbar-comparison
- **Date**: 2026-10-15
- **Reference**: https://github.com/steipete/CodexBar
- **Summary**: Add the next agents whose limits can be read without browser cookies: Gemini CLI (`~/.gemini/oauth_creds.json` against Google's internal code-assist quota endpoint) and GitHub Copilot (device-flow login against the Copilot usage API).

> The most requested next agents. Both use files or a device flow, so they fit AgentTacho's security stance; Gemini's endpoint is undocumented like the Claude and Codex ones. Browser-cookie providers (Cursor, claude.ai web and most of CodexBar's 104) stay out: they need Full Disk Access or the browser's Safe Storage secret. Medium impact, medium effort.

### admin-api-org-spend

- **Source**: codexbar-comparison
- **Date**: 2026-10-15
- **Reference**: https://github.com/steipete/CodexBar
- **Summary**: Optional account source for authoritative organization spend: Anthropic Admin API (cost and usage reports) and OpenAI Admin API costs, instead of estimating from local logs.

> Useful for company accounts where local logs only cover one machine. Admin keys must live in the Keychain (or a 0600 file) and be documented in the security statement. Medium impact, medium effort.

### provider-descriptor-abstraction

- **Source**: codexbar-comparison
- **Date**: 2026-10-15
- **Reference**: https://github.com/steipete/CodexBar
- **Summary**: Before adding a fourth provider type, introduce a provider descriptor with an ordered list of fetch strategies and per-provider credential adapters, plus a test that keeps provider-specific code out of shared code.

> CodexBar adds providers quickly through `ProviderDescriptor` and `ProviderFetchStrategy` and guards the boundary with `ProviderArchitectureGatekeeperTests`. Low impact now, medium effort; pays off with Gemini and Copilot.

### universal-build

- **Source**: codexbar-comparison
- **Date**: 2026-10-15
- **Reference**: https://github.com/steipete/CodexBar
- **Summary**: Build a universal binary (Apple Silicon and Intel) if nothing in the code is arm64 specific.

> CodexBar ships universal builds. Cheap reach increase; the cask's `depends_on arch: :arm64` and the README would change. Low impact, low effort.

### widget

- **Source**: codexbar-comparison
- **Date**: 2026-10-15
- **Reference**: https://github.com/steipete/CodexBar
- **Summary**: A WidgetKit widget with the current percentages and budgets.

> Visible without opening the menu. Needs a widget extension target, an app group and a shared snapshot, which the SwiftPM build does not support well. Medium impact, high effort.

### threshold-hooks

- **Source**: codexbar-comparison
- **Date**: 2026-10-15
- **Reference**: https://github.com/steipete/CodexBar
- **Summary**: Run a user-chosen local executable on events such as threshold crossed, limit reached, window reset or source unavailable.

> CodexBar runs hooks without a shell and never passes provider secrets to them; that is the design to copy. Power-user automation. Low impact, low effort.

### activity-history

- **Source**: user
- **Date**: 2026-10-15
- **Reference**: https://github.com/steipete/CodexBar (Usage & Spend page)
- **Summary**: Keep an overall track record of usage and show it in two calm graphics, outside the dropdown: a "Token activity" heatmap (one cell per day or week, toggles Daily / Weekly / Cumulative, total for the last year) and an "Estimated spend" bar chart (last 30 days, stacked per harness or account, click a bar for that day's breakdown per model).

> Don't overwhelm: the dropdown stays as it is; the history lives in its own Settings tab (or an "Activity" window from the gear menu), with one headline number per chart and details only on click. Needs AgentTacho's own store of daily aggregates (tokens and estimated cost per day, harness, account and model), because Claude Code deletes its session logs after 30 days by default (`cleanupPeriodDays`) and the logs can't serve a year view. Aggregates only, no prompts or project contents; document location and retention in the security statement. Related: usage-history-chart (burndown of subscription windows), which could share the same store.

### shared-arrangement-resolution

- **Source**: deep-review
- **Date**: 2026-10-15
- **Reference**: 009-explicit-group-management
- **Summary**: `reconcilingArrangement` resolves `previous.arrangedEntries` three times per apply; compute it once and derive base, positions and order from it.

> Cheap at realistic sizes (tens of entries), but the function runs on the MainActor apply path and the work is easy to share.

### empty-group-notify-test-strength

- **Source**: deep-review
- **Date**: 2026-10-15
- **Reference**: 009-explicit-group-management
- **Summary**: The "empty group never notifies" assertion cannot fail at 0% because thresholds at or below 0 are normalized away; only the re-baseline half is a real test.

> Informational: a stronger check would need a group whose computed spend could be non-zero without members, which the aggregator never produces.

### lenient-run-out-marker-key

- **Source**: deep-review
- **Date**: 2026-10-15
- **Reference**: 011-pace-forecast
- **Summary**: A hand-edited non-boolean `showsRunOutMarker` rejects the whole configuration, while `arrangement` is read leniently; the README configuration section does not mention the key.

> Decoding it with `try?` like `arrangement` and documenting it would keep a typo from disabling the app's settings.

### pace-for-old-observations

- **Source**: deep-review
- **Date**: 2026-10-15
- **Reference**: 011-pace-forecast
- **Summary**: Local-only Codex values can be hours old but are not marked stale, so their pace line and bar marker describe the observation time, not the present.

> Spec 011 now drops run-outs already in the past (FR-005); a maximum observation age, or a note with the observation time, could make old values clearer.

### coalesce-last-good-writes

- **Source**: deep-review
- **Date**: 2026-10-15
- **Reference**: 010-keep-last-good-values
- **Summary**: last-good.json is rewritten after every successful refresh, and twice when both Claude and Codex fetched in the same refresh.

> Within FR-013 and cheap today; a single combined replace per refresh (or a short debounce in LastGoodStore) would halve the writes.

### single-source-pill-state

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 012-colored-bar-levels
- **Summary**: `BarEntryPresentation` stores the pill level three times (`iconTone`, `textTone`, `pill`), so states like a red pill with orange-pill text are representable.

> An `EntryStyle` enum (plain with a text tone, or pill with a level) would make invalid combinations impossible and simplify `usesColor`.

### diagnostic-log-line-cap

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 012-colored-bar-levels
- **Summary**: `DiagnosticLog.append` sanitizes control characters but never caps the length of one line, so the 5 MB promise depends on every caller bounding its input.

> A length cap inside `append` would cover all callers; spec 012 clips its own note for now.

### increased-contrast-pill-check

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 012-colored-bar-levels
- **Summary**: The increased-contrast cells of SC-004 cannot be resolved in tests without changing the system setting, and on this OS the accessibility appearance names resolve to the normal colors.

> The walkthrough should check pill legibility with "Increase contrast" turned on, in light and dark.

### replayed-results-as-health

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 014-credential-notifications
- **Summary**: Credential health is derived from entry state, so results replayed without a request (reprice, quick-retry kept entries, Codex not-due) count as working or failing, not as "unchanged" (spec 014 FR-001).

> Harmless in steady state, but after a baseline reset (Codex live limits off and on quickly) a replay can become the baseline. Document it, or carry a "request sent" marker on entries.

### expiry-notice-without-reread

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 014-credential-notifications
- **Summary**: An expired episode can notify on a snapshot that did not read the credential again, up to one refresh interval after the agent renewed the token.

> Allowed by FR-001 and FR-005; a "credential read this refresh" marker would tighten it.

### log-silent-tracker-transitions

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 014-credential-notifications
- **Summary**: Silent credential tracker decisions (failing baseline, episode inside the expiry delay, result ignored after a directory change) leave no log line.

> "I never got a notification" is the likely support question; one log line per transition (not per refresh) would answer it.

### runbook-app-layer-notifications

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 014-credential-notifications
- **Summary**: Notification Center removal, leftover removal at launch, queue dropping and the click behavior are verified only up to the UsageCore event.

> The walkthrough runbook should cover them by hand.

### verification-progress-in-core

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 013-auto-update
- **Summary**: The R4 verification order of a one-click install is driven by the app, which re-invokes the six-argument `UpdateVerification.verdict` after each step.

> A small `VerificationProgress` value in UsageCore that records each step and returns the first failure would make the order a tested decision.

### update-cleanup-on-quit

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 013-auto-update
- **Summary**: Quitting during an update download leaves the hidden mount, the partial disk image and a running tool until the next launch.

> A willTerminate handler that cancels, force-detaches and removes the update folder would clean up right away; next-launch cleanup stays as the fallback.

### bounded-relaunch-helper

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 013-auto-update
- **Summary**: The relaunch helper polls for the old process without a time limit, and nothing handles a deferred termination.

> Nothing defers termination today; a bounded wait and a fallback state would keep the line from staying at "Installing" if that changes.

### notarized-code-requirement

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 013-auto-update
- **Summary**: The update's designated requirement could include `and notarized`, so notarization is checked by the Security framework, also for the staged copy.

> This removes the dependence on parsing spctl text; like spctl it needs a stapled ticket or a network connection.

### transient-flag-equality

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 016-adaptive-refresh
- **Summary**: `TransientFlag` is public with an `==` that is always true, used to keep per-refresh facts (`reachedService`, `attempted`) out of entry equality; every carry-over path must reset them.

> Per-refresh transport facts belong on the source result, not on the entry.

### unified-endpoint-pace-gating

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 016-adaptive-refresh
- **Summary**: Claude is paced by switching the run to reprice mode, Codex by a `codexPaceDue` flag on `RefreshContext`, with different reuse log lines.

> A per-endpoint decision set on the context would unify both and make a third paced endpoint cheap.

### scheduled-call-spacing-invariant

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 016-adaptive-refresh
- **Summary**: `.scheduled` has no minimum spacing of its own; the bound on endpoint calls comes from the pace arithmetic and the app timer re-arm.

> A core invariant (no scheduled call within about a minute of the last attempt) would turn a future re-arm regression into a no-op instead of a request per second.

### undocumented-lock-notifications

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 016-adaptive-refresh
- **Summary**: Idle detection uses the undocumented `com.apple.screenIsLocked` and `com.apple.screenIsUnlocked` notifications.

> If they stop firing in a future macOS, idle falls back to the 10-minute input threshold, which is still safe.

### timer-rearm-ordering

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 016-adaptive-refresh
- **Summary**: Every snapshot cancels and re-creates the app timer task with several actor hops; scheduling correctness depends on how unstructured tasks interleave with the coordinator.

> Publishing the next scheduled time and the pace line with the snapshot would remove the ordering sensitivity.

### idle-poll-tolerance

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 016-adaptive-refresh
- **Summary**: The idle poll wakes the process every 60 s without a sleep tolerance.

> `Task.sleep(for:tolerance:)` with a slightly shorter interval would let the system coalesce the wakeup and still meet FR-011.

### activity-tolerance-boundary-test

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 016-adaptive-refresh
- **Summary**: The 5 s tick tolerance on the activity branch of `shouldCall` has no boundary test.

> Pair it with the FR-006 clarification that the tolerance applies to both conditions.

### homebrew-auto-updates

- **Source**: user
- **Date**: 2026-10-16
- **Reference**: 013-auto-update
- **Summary**: Declare `auto_updates true` in the `agenttacho` cask and let Homebrew installs use the one-click Install too, instead of copying `brew upgrade --cask agenttacho`.

> With `auto_updates true`, Homebrew leaves the app's updates to the app (`brew upgrade` skips it unless `--greedy`), as for Sparkle apps. Spec 013 would treat a cask-managed install like a DMG install (FR-012, FR-013) and the release script would add the stanza to the cask. Trade-off: `brew list` and `brew outdated` keep the installed cask version until `brew upgrade --greedy`, and `--greedy` reinstalls over an already updated app. README Installation and the cask caveats would need to explain it.

### budget-discard-on-config-edits

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 017-burn-rate-escalation
- **Summary**: Budget observations are discarded on amount, period, member and price changes, but not when a new log directory, Codex home, OpenCode directory or attribution change makes a budget's spend jump without new usage; that jump can show a false "↑" for up to an hour.

> The spec's own reason for discarding ("the percent of a budget can jump without any new usage") applies to these edits too; folding them into the fingerprint or the reprice flag would close the gap.

### opencode-resource-limits

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 015-fix-soon-batch
- **Summary**: The hardened OpenCode connection sets no `SQLITE_LIMIT_LENGTH` and no progress handler, so a crafted `opencode.db` can still exhaust memory or stall a refresh with huge values or expensive innocuous expressions.

> SQLite's guidance for untrusted databases recommends a lower length limit and a wall-clock progress handler; both fail as an ordinary source error.

### release-exit-phase-naming

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 015-fix-soon-batch
- **Summary**: In release.sh the `published` exit phase now only covers a failed draft switch, and the later `phase="published"` assignment is dead.

> A dedicated phase name and message would keep the exit trap's meaning explicit for the next change.

### shared-canonical-path

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 015-fix-soon-batch
- **Summary**: LogDirectoryScanner keeps its own copy of the canonical path function that SessionLogSource dedup and Attributor use.

> Spec 015 FR-006 attribution depends on the copies staying identical; one shared `Paths.canonical` would remove the risk.


### older-window-suppression-log

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 015-fix-soon-batch
- **Summary**: Threshold observations with an earlier window end are ignored without limit and without a log line. A changed credential directory or Codex home re-baselines (fixed in spec 015 verification), but signing in to another account in the same directory can still silence that account for up to a window.

> A diagnostic line, or a re-baseline after repeated older ends, would make this visible and bounded.

### immutable-release-retry-advice

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 015-fix-soon-batch
- **Summary**: With GitHub's immutable releases enabled, the draft switch of `REPLACE=1` always fails and the retry advice loops.

> The failure message could name immutable releases and suggest a new patch version.

### downgrade-in-final-line

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 015-fix-soon-batch
- **Summary**: The "deliberate tier downgrade" statement of `ALLOW_TIER_DOWNGRADE=1` only appears in preflight, not in the final `done:` line of a release.

> Repeating it at the end keeps it visible after a long build and notarization log.

### threshold-source-stamped-entries

- **Source**: verify
- **Date**: 2026-10-16
- **Reference**: 015-fix-soon-batch
- **Summary**: The threshold tracker re-baselines when a credential directory or Codex home changes (spec 015 FR-002), but reads the directory from the current configuration; a refresh in flight during the change, or Codex entries carried over after a failed limits read, can make the new baseline record the old login's window.

> Stamping the directory or home on `SubscriptionEntry` and `CodexLimitsEntry` and skipping mismatched entries, as the tracker already does for period, members and live limits, would close it.

### budget-formatting-in-core

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 018-account-budget-subtitle
- **Summary**: `BudgetAmountFormatter` and `GroupListSubtitle` live in a file named after `AccountBudgetDescription`, while the dropdown's currency formatting (`UsageFormat`, including the near-duplicate `UsageFormat.budget`) stays in the view layer.

> Moving `UsageFormat`'s pure functions into UsageCore next to the new formatter would give amount formatting one home and bring it under the testable-logic rule.

### literal-sc004-amount-test

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 018-account-budget-subtitle
- **Summary**: `bothListsShowTheSameAmountText` derives its expected value from the formatter both lists call, so it only catches a list that stops calling it.

> Asserting the literal "$400 / month" on both outputs would make the SC-004 test independent of the formatter's implementation.

### pace-line-plan-list-wording

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 019-pace-line-names-plan
- **Summary**: The pace line joins slowed plan names with " and " and reuses the generic "no agent activity" reason, which fits exactly two `PacedEndpoint` cases.

> A third paced endpoint would read "A and B and C"; switching to `ListFormatter` or an explicit two-or-more rule with a test would keep the line natural.

### twelve-hour-test-icu-space

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 019-pace-line-names-plan
- **Summary**: `bothPlansTwelveHour` hard-codes U+202F before "AM", which depends on the toolchain's ICU data.

> Normalizing the narrow no-break space before comparing would keep the test stable across macOS and toolchain versions.

### pace-line-ui-manual-checks

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 019-pace-line-names-plan
- **Summary**: Spec 019 FR-005 (accessibility text equals the line) and FR-007 (wrapping, no truncation) live in the SwiftUI layer and have no automated test.

> The walkthrough should check the longest line (both plans, 12 hour time, another day) and VoiceOver by hand.

### signing-text-in-log-line

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 020-about-tab-update-layout
- **Summary**: `AppVersionInfo.Signing.text` returns display strings made for the removed About Signing row, and its only production caller is now the space-separated `key=value` update log summary.

> Logging the raw tier names (`developer-id`, `self-signed`, `ad-hoc`, `notarized=true|false`) would keep the log line machine-readable and let the display formatter go.

### no-answer-flag-after-precheck

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 021-recover-stuck-offline
- **Summary**: A failure before a request (expired or missing sign-in) leaves the spec 021 no-answer flag set, so each "Refresh now" within 60 s re-reads the credential (a keychain read for Claude) and logs, without sending a request.

> Decide whether the flag should follow the last request or the last attempt; clearing it on a pre-request failure would remove the extra reads.

### shared-endpoint-gate-type

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 021-recover-stuck-offline
- **Summary**: The "Refresh now" bypass lives twice in different shapes: a per-home Bool in the Codex fetch gate, and a per-account Set plus a policy flag for Claude.

> One per-target gate type (spacing, block, no-answer flag) used by both sources would keep the two rule sets in sync.

### bypass-click-floor

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 021-recover-stuck-offline
- **Summary**: There is no minimum gap between spec 021 bypass requests; each click after a finished run sends one request per no-answer account or Codex home.

> A short floor (5 to 10 s) would cap token-carrying requests during a fast-failing outage; the spec currently relies on the user's clicks only.

### partial-run-backoff-reset

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 021-recover-stuck-offline
- **Summary**: A successful partial run (no-answer-only or quick retry) resets the global rate-limit backoff and last outcome, also for accounts that were not asked.

> A partial `record` variant that only updates the last attempt and sets a block on 429 would keep the backoff history intact.

### richer-network-failure-detail

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 021-recover-stuck-offline
- **Summary**: The no-answer log detail lacks the stream error domain and the elapsed time of the failed request.

> Both are privacy-safe integers; with them the next stuck-offline incident could tell an in-process path problem from blackholed packets.

### double-click-two-requests

- **Source**: deep-review
- **Date**: 2026-10-16
- **Reference**: 021-recover-stuck-offline
- **Summary**: A double click during a fast-failing bypass run sends two requests per service back to back (the run plus its follow-up), which FR-006 allows.

> Skipping the follow-up's bypass when the running run was itself a bypass started a few seconds earlier would keep one gesture to one request.

### single-app-identity

- **Source**: deep-review
- **Date**: 2026-10-17
- **Reference**: 023-rebrand-agenttacho
- **Summary**: The bundle identifier and the repository slug are spelled out in several places (Info.plist, build-app.sh, UpdateOutcome, AppLinks, UpdateSource, RunningInstance, lib.sh).

> A small `AppIdentity` in UsageCore that `UpdateOutcome.folderName`, `AppLinks`, `UpdateSource.official` and `RunningInstance` derive from would leave one Swift place to change on the next rename.

### watch-for-a-late-agenttacho

- **Source**: deep-review
- **Date**: 2026-10-17
- **Reference**: 023-rebrand-agenttacho
- **Summary**: The running-copy check runs only at AgentTacho's launch, so an AgentTacho started later by its leftover login item runs alongside unnoticed.

> Watching `NSWorkspace.didLaunchApplicationNotification` for the legacy identifier while AgentTacho runs would show the same alert; until then the README's "delete AgentTacho.app" step is the fix.

### allowlist-stale-alternatives

- **Source**: deep-review
- **Date**: 2026-10-17
- **Reference**: 023-rebrand-agenttacho
- **Summary**: The name check marks a whole allowlist line as used when any one of its `|` alternatives matches, so dead alternatives accumulate unnoticed.

> One phrase per allowlist line, or per-alternative usage tracking, would keep the list as tight as the stale check intends.

### startup-order-test

- **Source**: deep-review
- **Date**: 2026-10-17
- **Reference**: 023-rebrand-agenttacho
- **Summary**: That the move runs before any store creates its folder, and after the single-instance check, lives untested in `AppModel.init`.

> A small `Startup.prepare(paths:log:)` in UsageCore, called first by `AppModel.init`, would make the order and the "move" log lines testable.

### panel-resize-before-window

- **Source**: deep-review
- **Date**: 2026-10-19
- **Reference**: 026-dropdown-layout-polish
- **Summary**: If both height measurements arrive before `WindowAccessor` sets the panel, the dropdown is never resized to the measured height, because `onChange(of: panel)` does not resize.

> Calling `resizePanel(to: panelHeight)` from `onChange(of: panel)` once both heights are known would close the gap; older than spec 026, possibly harmless.

### coverage-member-displays-by-id

- **Source**: deep-review
- **Date**: 2026-10-19
- **Reference**: 026-dropdown-layout-polish
- **Summary**: `CoverageReport.memberDisplays` is keyed by group name and keeps only the first of two groups with the same name.

> Keying by group id (the tests already resolve the group) would keep the coverage exact for future scenarios.

### headline-window-module-placement

- **Source**: deep-review
- **Date**: 2026-10-19
- **Reference**: 027-headline-window-switch
- **Summary**: `HeadlineWindow` lives under `Sources/UsageCore/Bar/`, but about half of it (`header`, `codexHeadlineIndex`, the `choice(for...)` helpers) serves the dropdown only.

> If it grows, move it to a neutral folder (for example `Headline/`) or split off the dropdown helpers; one `HeadlineWindow.resolve(account:snapshot:)` shared by the bar, the dropdown and the coverage report would also remove three copies of the input selection.

### settings-pending-edit-overwrites-hand-edit

- **Source**: deep-review
- **Date**: 2026-10-19
- **Reference**: 027-headline-window-switch
- **Summary**: While Settings has unapplied edits, a hand edit of config.json picked up by a refresh is carried over only for the headline choices, so the next Settings apply writes over the rest of the hand edit.

> Older than spec 027 (a refresh already did this); the Settings `onChange(of: model.configuration)` could also take over fields the draft does not change.

### section-stripe-type

- **Source**: deep-review
- **Date**: 2026-10-19
- **Reference**: 028-section-bands
- **Summary**: `BandStyle` serves as both the section stripe (plain or tinted) and the band style (plus footer), so "sections never get the footer band" is held by a test, not the type.

> A `SectionStripe { plain, tinted }` returned by `SectionBands.stripes`, mapped to `BandStyle` where the fill is drawn, would make the invariant hold at compile time.

### section-stripes-single-entry-point

- **Source**: deep-review
- **Date**: 2026-10-19
- **Reference**: 028-section-bands
- **Summary**: The dropdown and the demo coverage report both call `SectionBands.stripes(arrangedCount:unassignedShown:)` with the same inputs; nothing ties them together beyond the shared calls.

> A `SectionBands.stripes(for: Configuration, snapshot: UsageSnapshot?)` used by both would remove the chance of drift and give FR-003 (error lines are not sections) an explicit test.

### footer-band-before-panel-resize

- **Source**: deep-review
- **Date**: 2026-10-19
- **Reference**: 028-section-bands
- **Summary**: The footer band reaches the panel's bottom edge only once `resizePanel` has matched the window to `panelHeight`; before that, a plain strip could show below it.

> Not seen so far; if the walkthrough shows it, draw the footer fill with `.background(alignment: .bottom)` on the root or let it extend with `.frame(maxHeight: .infinity, alignment: .top)`.

### bar-item-direction-default

- **Source**: deep-review
- **Date**: 2026-10-20
- **Reference**: 030-threshold-levels-direction
- **Summary**: `BarItem` takes its value already in the display direction but works out its run-out glyph from a `direction` parameter that defaults to `.used`, so a new call site can mix a remaining value with a used glyph.

> Pass the glyph in already resolved, or hand `BarItem` a `DirectedPercent` (or a direction with no default) and derive the value, the words and the glyph from it.

### log-direction-on-settings-save

- **Source**: deep-review
- **Date**: 2026-10-20
- **Reference**: 030-threshold-levels-direction
- **Summary**: The "saved from settings" log line says only "display only" when the direction switches, so a support log cannot tell which direction was in effect.

> One word in the save line (", direction remaining") would match "my numbers are inverted" reports to the setting.

### downgrade-drops-global-keys

- **Source**: deep-review
- **Date**: 2026-10-20
- **Reference**: 030-threshold-levels-direction
- **Summary**: An older AgentTacho saves only the keys it knows, so a downgrade followed by an upgrade resets `displayDirection` (and every later global key) to its default without a log note.

> Either document it in docs/configuration.md or keep unknown top-level keys on write.

### notification-queue-direction-test

- **Source**: deep-review
- **Date**: 2026-10-20
- **Reference**: 030-threshold-levels-direction
- **Summary**: Crossings queued before authorization read the direction when posted (FR-016), but that rests on `NotificationPresenter` calling its closure in `post(_:)`, which no test covers.

> If the presenter's queue moves into UsageCore, a test can queue a crossing in direction used and drain it in direction remaining.

### clip-notes-by-scalars

- **Source**: deep-review
- **Date**: 2026-10-21
- **Reference**: 032-dropdown-theme
- **Summary**: `Configuration.clipped` cuts load-note values by grapheme clusters, so a value with many combining marks per character passes the 32-character bound and lands in the diagnostic log whole.

> Log lines stay single-line (`DiagnosticLog.singleLine`), so this is only log bloat from the user's own file; clipping by Unicode scalars would make the bound strict for every caller.

### shared-system-color-mapping

- **Source**: deep-review
- **Date**: 2026-10-21
- **Reference**: 032-dropdown-theme
- **Summary**: The contrast tests map system roles to `NSColor` (labelColor, secondaryLabelColor, systemOrange, systemRed) separately from `DropdownColors`, which maps them to SwiftUI styles; nothing binds the two.

> A shared role-to-NSColor helper would keep FR-013's "real colors" honest if `DropdownColors` changes.

### increase-contrast-system-variants

- **Source**: deep-review
- **Date**: 2026-10-21
- **Reference**: 032-dropdown-theme
- **Summary**: The Increase Contrast variants of the system text colors (dark primary, secondary, orange; light primary) are never resolved in tests, only in the walkthrough.

> The dark panel's Increase Contrast footer and a hovered tinted row with an orange note are the hardest backgrounds; the walkthrough should name them, or a test could apply the normal colors to the stronger bands as a stand-in.

### codex-credit-off-critical-path

- **Source**: deep-review
- **Date**: 2026-10-21
- **Reference**: 033-free-reset-tickets
- **Summary**: The Codex credit request runs after the plan-limit request in the same task, so a slow credit endpoint delays the whole snapshot by up to 10 s per refresh.

> FR-005's timeout limits the delay but does not remove it. The read could run as a detached child task and its tickets could show one refresh later, which needs a spec decision.

### codex-credit-backoff

- **Source**: deep-review
- **Date**: 2026-10-21
- **Reference**: 033-free-reset-tickets
- **Summary**: A credit endpoint that keeps answering 404, 403 or 429 is asked again after every successful plan-limit request. Its `Retry-After` is ignored, and there is no off-for-run state like Claude's flag has.

> A permanently gone endpoint doubles the requests to chatgpt.com, and a credit 429 could push the plan-limit request into rate limiting. Changing this means amending FR-001 ("after each successful plan-limit request").

### flag-refusal-on-403

- **Source**: deep-review
- **Date**: 2026-10-21
- **Reference**: 033-free-reset-tickets
- **Summary**: FR-004 repeats a flagged request refused with 403, but the app classifies 403 as a rejected sign-in elsewhere, so the token is sent again right after a rejection.

> The spec names 403 explicitly, and the cost is bounded (one repeat, then the flag is suspended). Worth revisiting if a 403 turns out to always mean a rejected sign-in.

### expiry-record-emitted-vs-posted

- **Source**: deep-review
- **Date**: 2026-10-21
- **Reference**: 033-free-reset-tickets
- **Summary**: The expiry notice record saves a step as soon as it is emitted, whether it is posted, queued, logged only or dropped (permission denied, switch off at drain).

> This matches threshold notifications. A step lost while permission is denied never comes back, even across relaunches. A presenter callback could confirm posts before the key is saved.

### same-directory-login-switch

- **Source**: deep-review
- **Date**: 2026-10-21
- **Reference**: 033-free-reset-tickets
- **Summary**: Tickets are reset only when the configured directory or Codex home changes. If the user switches to another login in the same directory and the next ticket read fails, the previous login's tickets stay visible and can notify.

> FR-003's keep-on-temporary-failure rule allows this. A credential fingerprint next to the kept tickets would close the gap, which needs a spec decision.

### legacy-notes-injected-paths

- **Source**: deep-review
- **Date**: 2026-10-22
- **Reference**: 034-settings-sidebar-directories
- **Summary**: The load notes for dropped `logDirectories` and `codexHomes` entries expand `~` with a fresh `Paths()` (the real home), not the `Paths` the store and sources were built with.

> Identical in production today. With an injected home (tests, a future relocated home) the "already covered" and "always read" decisions could disagree with what is scanned. Passing `Paths` through `decoder.userInfo` next to the notes would close it.

### directory-vocabulary

- **Source**: deep-review
- **Date**: 2026-10-22
- **Reference**: 034-settings-sidebar-directories
- **Summary**: The UI now says "Claude Code directory", while many doc comments and type names (`duplicateCredentialDirectory`, LastGoodStore, ThresholdTracker) still say "credential directory".

> Not wrong, since the key stays `credentialDirectory`, but readers may take them for two concepts. Say "Claude Code directory (`credentialDirectory`)" when those comments are touched next.

### codex-session-id-collision

- **Source**: deep-review
- **Date**: 2026-10-22
- **Reference**: 035-additional-session-directories
- **Summary**: Codex sessions from main and additional homes share one id space for the parent lookup, so a sandbox rollout carrying the id of a host session could decide that host session's auth mode.

> Needs a known or copied session id, so it is unlikely. Keying the lookup by origin, or letting main homes win on a collision, would close it.

### wildcard-cap-drops-newest

- **Source**: deep-review
- **Date**: 2026-10-22
- **Reference**: 035-additional-session-directories
- **Summary**: Above 100 matches the cap keeps the first 100 in name order, so with timestamped sandbox folder names the newest folders are the ones dropped.

> A spec choice (spec 035 FR-005). A later spec could order by modification date or make the cap configurable.

### prompt-text-steers-profile

- **Source**: deep-review
- **Date**: 2026-10-27
- **Reference**: 037-profile-account-matching
- **Summary**: Profile detection takes any configured directory followed by `/projects/` in a shape line, so text in the system prompt (for example a cloned repository's CLAUDE.md that mentions another profile's path) can name a profile or make a line ambiguous.

> Follows FR-001 as written; no confidentiality impact. Anchoring on `<dir>/projects/<segment>/memory/` or documenting the effect would tighten it.

### profile-counts-carry-over

- **Source**: deep-review
- **Date**: 2026-10-27
- **Reference**: 037-profile-account-matching
- **Summary**: The FR-012 log counts use the profile in effect at the end of a read, so an open session keeps counting as "named" after a format change until new session files start.

> A third count ("no shape line in this read") would show a Claude Code format change sooner.

### single-regex-matching-path

- **Source**: deep-review
- **Date**: 2026-10-27
- **Reference**: 038-match-rule-operators
- **Summary**: `MatchRule.matches` and `MatchRuntime` are two entry points for custom rules; only the runtime has the time limit, sit-out and match memory.

> A future caller of `MatchRule.matches` over many records would bypass the bound; one path, or a narrower public surface, would prevent it.

### sheet-validation-scope

- **Source**: deep-review
- **Date**: 2026-10-27
- **Reference**: 038-match-rule-operators
- **Summary**: The new account sheet validates the whole draft, so another account's invalid hand-edited pattern refuses "Add".

> Consistent with FR-005 but broader than FR-013; the sheet could check only the new account and leave the rest to the window's autosave.

### per-refresh-regex-budget

- **Source**: deep-review
- **Date**: 2026-10-28
- **Reference**: 038-match-rule-operators
- **Summary**: The 50 ms regex limit applies per record, so a pattern that takes a few milliseconds on every long line never sits out and slows every refresh.

> A cumulative budget per condition and refresh (treated like a time-out once crossed) would bound moderately slow patterns too; the docs now describe the per-record limit.

### shared-retry-protocol

- **Source**: deep-review
- **Date**: 2026-10-28
- **Reference**: 038-match-rule-operators
- **Summary**: The FR-007 retry protocol (flags, retry tiers, match memory, sit-out log lines) is written separately in LogIndex, the Codex source and the OpenCode source.

> It already diverged once (OpenCode retry order); one shared helper would keep the sources aligned.

### keep-kind-on-bad-condition

- **Source**: deep-review
- **Date**: 2026-10-28
- **Reference**: 038-match-rule-operators
- **Summary**: An unreadable Codex condition falls back to API key without a condition, which counts every API-key session, and a readable kind is dropped when only the condition is unreadable.

> Keeping the kind with a condition that matches nothing (as for an invalid pattern) would honor "a condition never widens"; needs a spec change to FR-011.

### grown-file-retry-semantics

- **Source**: deep-review
- **Date**: 2026-10-28
- **Reference**: 038-match-rule-operators
- **Summary**: A sat-out session file that grew counts as retried including its new lines, so a time-out only on a new line gives the condition up.

> That keeps the cost bounded (SC-005); FR-007 could state it, or give up only on time-outs in records read before.

### demo-budget-pace-follows-calendar

- **Source**: screenshot capture
- **Date**: 2026-10-27
- **Reference**: 037-profile-account-matching (site screenshots)
- **Summary**: The demo's monthly "Company budget" (430 of 500 US$) is ahead of pace only early in the month. Captured late in the month it is on pace, so the `budget` shot loses the orange pace note its alt text promises. Spec 037 kept the previous budget shots for that reason.

> Fix in the demo scenario: let the group's spend follow the elapsed part of the period (or pin the demo clock), and add a coverage check that the shot budget is `ahead` at any launch date.


### digest-path-app-files

- **Source**: deep-review
- **Date**: 2026-10-28
- **Reference**: 039-faster-session-scan
- **Summary**: The scan bench refuses a digest path under the agents' and session directories, but not the app's own configuration or imported-prices file, so a typo in `DIGEST` could overwrite them.

> Refusing `~/.config/agenttacho` as well would keep the bench's promise never to change the configuration.

### scan-io-throttle-visibility

- **Source**: deep-review
- **Date**: 2026-10-28
- **Reference**: 039-faster-session-scan
- **Summary**: The scan workers run at utility priority, which also throttles their disk reads behind other I/O. The bench was measured without competing load, and the refresh line does not say which priority or worker count ran.

> Log the worker count and priority once, and bench under synthetic I/O load before tuning further.

### bench-code-in-app-binary

- **Source**: deep-review
- **Date**: 2026-10-28
- **Reference**: 039-faster-session-scan
- **Summary**: The bench logic in `UsageCore/Bench` is linked into the shipped app, and build-app.sh's plain `swift build` also compiles `scan-bench`.

> A separate library target that only `ScanBench` depends on, as `DemoMode` does, would keep it out of the app.

### fixture-digest-provenance

- **Source**: deep-review
- **Date**: 2026-10-28
- **Reference**: 039-faster-session-scan
- **Summary**: `make bench-digests` regenerates the committed fixture digests from the current code, so after a later rerun nothing shows that they still come from the old code.

> Run it with the baseline binary (`BENCH_BIN`) when fixtures change, or name the generating commit in the digest header.

### hand-written-field-extractor

- **Source**: benchmark
- **Date**: 2026-10-28
- **Reference**: 039-faster-session-scan (FR-020, approach B)
- **Summary**: SC-001 (under 3 s) and SC-002 (at most 200% CPU) hold together only when a first scan costs less than 6 s of CPU; it costs 6.0 to 6.8 s on the maintainer's corpus. `JSONDecoder` on the assistant records is the largest share of the profile (about 2300 of 3400 busy samples). The Codex reader sits at 58% of the baseline CPU against SC-006's 50%. The maintainer accepted these misses for spec 039.

> A hand-written extractor for the fields the record parser reads, behind its own differential test against the committed and real-corpus digests, is the measured next step; the bench and BENCHMARK.md give the before figures.

### codex-parse-byte-cap

- **Source**: deep-review
- **Date**: 2026-10-28
- **Reference**: 039-faster-session-scan
- **Summary**: The Codex reader hands every changed rollout file to one parse round and reads each whole, largest first, so the largest files sit in memory together; the Claude Code reader caps a batch at 64 MB.

> Split the Codex jobs into byte-capped batches as `LogIndex.batches` does, if long Codex sessions grow large.

### duplicated-scan-gate

- **Source**: deep-review
- **Date**: 2026-10-28
- **Reference**: 039-faster-session-scan
- **Summary**: The one-scan-at-a-time gate (flag, waiters, deferred reset) is written twice, in `SessionLogSource` and `CodexSessionSource`, with the reset factored differently.

> Extract a small `ScanGate` value both actors hold, so a later change to the gate is made once.

### scan-workers-api-shape

- **Source**: deep-review
- **Date**: 2026-10-28
- **Reference**: 039-faster-session-scan
- **Summary**: `ScanWorkers.offload` accepts closures and results that are not `Sendable` and boxes them unchecked, and `SessionLogSource` takes a `ScanWorkers` of its own next to the one its `LogIndex` uses for the count and the test hook, so callers pass it twice.

> Tighten `offload` to `@Sendable` closures and `Sendable` results, and give the workers one owner, for example the index's.

### raw-line-copies-without-rules

- **Source**: deep-review
- **Date**: 2026-10-28
- **Reference**: 039-faster-session-scan
- **Summary**: The Claude Code reader copies every assistant line and turns each kept raw line into a `String` during the merge, even when no rule reads raw lines (`attributor.needsRawLine` is false); the Codex path already skips this.

> Parse from a view without a copy and skip the raw lines when no rule needs them; measure it with the bench.

### claude-surface-breakdown

- **Source**: brainstorm
- **Date**: 2026-11-02
- **Reference**: 40-dynamic-plan-windows
- **Summary**: The Claude usage endpoint now returns `seven_day_breakdown`, the weekly window split by surface (Claude Code, Chats, Cowork, Other) in percent.

> Could show where the weekly quota went, for example as a tooltip or a small line under the 7-day row. Out of scope for brainstorm 40.

### phantom-toggle-spacer

- **Source**: deep-review
- **Date**: 2026-11-02
- **Reference**: 041-no-limit-accounts
- **Summary**: The Menu Bar tab keeps a hidden, constant "Show in bar" toggle in a No limit row only to keep the icon column aligned.

> A fixed-width leading column or a clear spacer would reserve the space without a phantom control that depends on `.hidden()` and `.accessibilityHidden(true)` staying in place.

### shared-budget-picker-tags

- **Source**: deep-review
- **Date**: 2026-11-02
- **Reference**: 041-no-limit-accounts
- **Summary**: `TokenBasedEditor` and `NewAccountSheet` each declare the "Own budget" and "No limit" picker sentinels, and list the choices in different orders.

> One shared enum for the budget choice would keep both pickers mapping the same tags as more choices arrive.

### claude-window-type-names

- **Source**: deep-review
- **Date**: 2026-11-02
- **Reference**: 040-dynamic-plan-windows
- **Summary**: In code, `ClaudeWindow` is the identity and `ClaudeLimit` is the window, the reverse of the spec glossary; the identity type still lives in `Pace/ObservationLog.swift`.

> Move the identity next to `ClaudeLimits` and consider renaming it `ClaudeWindowID` (and `ClaudeLimit` to `ClaudeWindow`) in a follow-up refactor.

### claude-limit-entry-scope-enum

- **Source**: deep-review
- **Date**: 2026-11-02
- **Reference**: 040-dynamic-plan-windows
- **Summary**: `ClaudeLimitEntry` encodes its scope as three independent fields (`hasModelScope`, `modelName`, `isSurfaceOnly`), so contradictory combinations are possible.

> An `enum Scope { case none, model(String?), surface }` would make the invalid states unrepresentable for the endpoint client and the demo.

### claude-answer-size-caps

- **Source**: deep-review
- **Date**: 2026-11-02
- **Reference**: 040-dynamic-plan-windows
- **Summary**: The size of the answer's `kind`, `group` and model name strings and the number of `limits` entries are not capped before they reach the log line, `last-good.json` and the configuration.

> Only a misbehaving endpoint could exploit it; capping string length and entry count (and a single-pass grouping by model) would bound the work and the log.

### model-limit-weekly-wording

- **Source**: deep-review
- **Date**: 2026-11-02
- **Reference**: 040-dynamic-plan-windows
- **Summary**: A model's first limit is always called "<model> weekly limit" (FR-011 "as today"), even when the model has only a non-weekly limit and FR-004 falls back to its first limit in response order.

> Say "weekly" only for a weekly group, and amend FR-011 if a model ever reports only a daily limit.

### load-sensitive-match-tests

- **Source**: walkthrough
- **Date**: 2026-11-02
- **Reference**: 038-match-rule-operators (seen during the 040 walkthrough)
- **Summary**: Two MatchRuntimeTests fail when the machine is busy: `tenThousandLinesStayFast` (1 s wall-clock limit) and `tenThousandLinesThroughTheKindFirstStep` (one record over the 50 ms regex limit switches the rule off, so fewer than 5000 lines match).

> Inject the clock or the per-record limit in these tests (or raise the limit for them), so `make test` stays deterministic while builds or the screenshot capture run.

### single-pass-no-amount-aggregation

- **Source**: deep-review
- **Date**: 2026-11-03
- **Reference**: 043-unified-token-accounts
- **Summary**: Each account without an amount builds three full breakdowns per refresh; spend, priced usage and unpriced rows could come from one pass.

> Not visible today, but the per-account cost roughly triples on heavy gateway months.

### own-budget-accessor-naming

- **Source**: deep-review
- **Date**: 2026-11-03
- **Reference**: 043-unified-token-accounts
- **Summary**: `TokenBasedSettings.ownBudget` now means "own budget with an amount" while users see one own budget with an optional amount.

> New callers of `ownBudget?.x` silently skip accounts without an amount; a rename (`budgetWithAmount`) plus `hasOwnBudget` would make intent explicit.

### editor-menu-bar-toggle-without-amount

- **Source**: deep-review
- **Date**: 2026-11-03
- **Reference**: 043-unified-token-accounts
- **Summary**: Without an amount the editor's disabled "Show in menu bar" shows the kept value (checked), while the Menu Bar tab shows it unchecked.

> Both satisfy the spec (FR-018 "disabled", FR-020 "unchecked"), but the two views of one setting disagree.

### no-limit-log-line-during-failure

- **Source**: deep-review
- **Date**: 2026-11-10
- **Reference**: 044-no-limit-groups
- **Summary**: While the record source fails, a group or own budget whose amount was cleared since the last good refresh has no carried entry and so no refresh log line.

> The support log loses the entity exactly when a configuration change meets a failing source; a fixed "no data, stale" line or a merge of the previous entries would keep it.

### priced-cost-vs-spent-naming

- **Source**: deep-review
- **Date**: 2026-11-10
- **Reference**: 044-no-limit-groups
- **Summary**: `UsageBreakdown.pricedCostUSD` (per model, drops mixed models) and `spentUSD` (per project) are near twins whose names do not say which is the real spend.

> Callers pick one at random; BreakdownView still totals with pricedCostUSD while member lines use spentUSD.

### group-member-tables-in-core

- **Source**: deep-review
- **Date**: 2026-11-10
- **Reference**: 044-no-limit-groups
- **Summary**: The member tables and member lines of a group without an amount are assembled in DropdownView (and copied in ScenarioCoverage) instead of one tested core function.

> The FR-024 coverage test checks a copy of the view's wiring, and the FR-014 table rule has no core test.

### effective-prices-cache

- **Source**: deep-review
- **Date**: 2026-11-10
- **Reference**: 044-no-limit-groups
- **Summary**: `effectivePrices(overrides:)` rebuilds the layered price table on every call, now once per no-limit group section and twice per Settings body evaluation.

> After a LiteLLM import the table holds thousands of entries; caching it in the model keyed by the override list would remove repeated main-thread work.

### refresh-log-name-clipping

- **Source**: deep-review
- **Date**: 2026-11-10
- **Reference**: 044-no-limit-groups
- **Summary**: Refresh log lines write owner names unclipped and the unpriced model list uncapped, unlike the load notes.

> No injection risk (singleLine escapes), only long lines; one shared helper could clip names and cap the list for all refresh lines.

### probe-thread-burst

- **Source**: deep-review
- **Date**: 2026-11-13
- **Reference**: 045-claude-automode-classifier-usage
- **Summary**: The decision log probe starts one thread per distinct in-window working directory on every refresh, even when no decision log exists anywhere.

> Caching the canonical path per raw directory for the window and limiting concurrent checks would cut the per-refresh syscall and thread burst.

### classifier-step-timing-log

- **Source**: deep-review
- **Date**: 2026-11-13
- **Reference**: 045-claude-automode-classifier-usage
- **Summary**: The classifier step's duration and bytes read are never logged.

> A slower refresh in the field cannot be traced to the probe or to attribution; a timing line above a threshold would make SC-004 observable.

### narrow-usage-record

- **Source**: deep-review
- **Date**: 2026-11-13
- **Reference**: 045-claude-automode-classifier-usage
- **Summary**: The shared `UsageRecord` gained `sessionKey`, `cwd` and `origin` for the classifier feature only.

> A per-session summary from `LogIndex` would keep the priced record narrow if more per-session context is needed later.

### foreign-decision-logs

- **Source**: deep-review
- **Date**: 2026-11-13
- **Reference**: 045-claude-automode-classifier-usage
- **Summary**: A decision log committed to a repository counts like Claude Code's own, and rows with future timestamps are kept.

> Dropping rows later than now plus a small skew, and saying in the README that a committed log counts too, would limit inflation from foreign files.

### opencode-mixed-layout-precedence

- **Source**: deep-review
- **Date**: 2026-12-16
- **Reference**: 047-opencode-v2-reader
- **Summary**: A database holding both layouts' ordinary tables reads as v1 per spec 047's clarification, but the upstream v2.5.1 migration retains the v1 tables, so new 2.x messages on a migrated database do not count.

> Either a marker-based 2.x selection for completed migrations or a diagnostic line for mixed databases would close the gap; needs a spec decision because the clarification explicitly chose v1-first.

### opencode-incomplete-id-observation

- **Source**: deep-review
- **Date**: 2026-12-16
- **Reference**: 047-opencode-v2-reader
- **Summary**: The incomplete-message set is re-queried on every refresh with no age or size bound, and nothing observes its growth.

> A one-time log note when the set exceeds a threshold, or an age bound (needs a spec amendment to FR-004), would keep abandoned streaming rows from silently growing per-refresh work.

### opencode-layout-change-log-line

- **Source**: deep-review
- **Date**: 2026-12-16
- **Reference**: 047-opencode-v2-reader
- **Summary**: A layout change resets a database's whole incremental state with no diagnostic line, so a migration that drops history looks like a mystery drop in usage.

> One "layout changed, reading as new" line next to the per-database summary would make the central migration scenario diagnosable; FR-005's no-layout-mention rule covers only empty databases.

### opencode-collect-extraction

- **Source**: deep-review
- **Date**: 2026-12-16
- **Reference**: 047-opencode-v2-reader
- **Summary**: `OpenCodeSource.collect` mixes refresh-level policy with the six-field per-database state machine in about 245 lines.

> Extracting the per-database read into a named method would make the watermark, incomplete and layout invariants reviewable on their own.

### opencode-duplicate-id-test

- **Source**: deep-review
- **Date**: 2026-12-16
- **Reference**: 047-opencode-v2-reader
- **Summary**: No test puts the same message id into two wildcard-matched databases, the copied-profile scenario where duplicated ids plausibly occur.

> Pinning that both records count (per-database keying) would catch a future switch to global id keyging that silently drops a profile.

### opencode-time-updated-index

- **Source**: deep-review
- **Date**: 2026-12-16
- **Reference**: 047-opencode-v2-reader
- **Summary**: The 2.x schema indexes `session_message` by session and creation time, not by `time_updated`, so the incremental queries may scan history as databases grow (v1 shares the pattern).

> An `EXPLAIN QUERY PLAN` check on a large database would tell whether a bounded strategy or an upstream index request is worth a spec change.

### parents-first-read-waves

- **Source**: deep-review
- **Date**: 2026-12-17
- **Reference**: 048-subagent-profile-inheritance
- **Summary**: On the first refresh that reads a subagent together with its parent, the subagent is read twice: its job is built before the parent's profile lands, so the reconcile pass re-reads it. Reading parents (and files whose parent is already indexed) in a first wave, then the remaining subagents, would drop the launch-refresh double read and the provisional rule-step attribution.

> Roughly three quarters of a session's data volume is in its subagent files, so the launch refresh re-parses that share a second time. The reconcile pass would stay as the safety net for late-naming parents and config changes; only the cold-start path changes. Worth a brainstorm if the spec 039 bench shows the first scan above target.

### retain-last-good-entry-on-failed-read

- **Source**: deep-review
- **Date**: 2026-12-17
- **Reference**: 048-subagent-profile-inheritance
- **Summary**: A transient read failure during a fresh (re)read drops a file's records for one refresh; they return when the next refresh sees the size mismatch. A policy that retains the last good entry on failure would close that gap for every fresh read, not only the reconcile re-read.

> The index deliberately treats an unreadable file as empty (spec 039 research R3), so the change would add a read-failure signal to the whole read pipeline; needs its own spec.

### shared-test-fixture-helpers

- **Source**: deep-review
- **Date**: 2026-12-17
- **Reference**: 048-subagent-profile-inheritance
- **Summary**: Three suites in LogIndexTests.swift now carry near-identical fixture helpers (record, write, append, scan, account, shape builders), each self-contained by convention. A shared extension would serve all of them when the fixture format changes.

> The duplication is the file's established pattern; consolidating is a standalone refactor with no behavior change.

### pile-redraw-only-on-change

- **Source**: deep-review
- **Date**: 2026-12-20
- **Reference**: 049-seasonal-snow
- **Summary**: Every active snow catcher runs its own 10 fps timeline and canvas while snow falls, scrolled-out ones included, and redraws its pile whether or not it changed. A per-pile version counter, or pausing piles outside the viewport, would bound the cost in long dropdowns.

> SC-004 (under 10% of a core, smooth scrolling) is measured by hand; the cost grows with the number of rows.

### santa-artwork-failure-log

- **Source**: deep-review
- **Date**: 2026-12-20
- **Reference**: 049-seasonal-snow
- **Summary**: A failed decode of the Santa gallop frames or the fallback leaves no trace in the diagnostics log; one log line on a Santa opening would surface a broken regenerated artwork file.

> FR-010 wants the sleigh skipped silently for the user, but a broken artwork file would only be noticed on Dec 24 to 26.

### seasonal-state-single-owner

- **Source**: deep-review
- **Date**: 2026-12-20
- **Reference**: 049-seasonal-snow
- **Summary**: SeasonalController and SeasonalScene each keep effect, reducedMotion and openedAt, and the log closure is injected by overwriting a property of the shared singleton on every opening. One owner and a log passed into opened(...) would be simpler.

> The duplicated state can drift; not a bug today.

### greeting-row-first-frame-resize

- **Source**: deep-review
- **Date**: 2026-12-20
- **Reference**: 049-seasonal-snow
- **Summary**: The opening's decision, and with it the New Year greeting row, is taken when the panel becomes key, after it was ordered front with its previous layout, so a greeting opening may grow the panel by 28 pt in its first frame.

> FR-022 says the dropdown never resizes while open; check by hand with the newyear preview and either accept it or soften FR-022 to "after the first frame".
