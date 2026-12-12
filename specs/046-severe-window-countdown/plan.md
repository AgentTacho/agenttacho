# Implementation Plan: Most Severe Window and Reset Countdown

**Branch** `046-severe-window-countdown`

**Date** 2026-12-12

**Spec** [spec.md](spec.md)

## Summary

Resolve preference and shown window together in UsageCore. Render a common selection in the menu bar and dropdown. Derive a reset countdown from the shown window and schedule the next visual change using the existing app model.

## Global Constraints

Account alerts, budget and group member values, group thresholds, provider data access, and ordering of the windows MUST retain their existing behavior. Existing switches that control color, symbols, and whether an account appears in the bar still apply.

## Technical Context

| Area | Project choice |
| --- | --- |
| Language and platform | Swift, SwiftUI and AppKit on the repository's supported macOS versions |
| Logic | UsageCore, currently shared by bar layout, dropdown and Settings |
| Data | Current Claude and Codex window observations and local configuration |
| Verification | Makefile targets, Swift Testing, demo scenario coverage and demo screenshots |
| Scope | Claude and Codex subscription displays. Data access, notifications and budget calculations stay on their existing paths. |

## Constitution Check

- I. Keep the spec and tests in the feature worktree for review and attribute AI assistance at commit time.
- II. Write failing UsageCore tests first. Keep window selection, text and refresh deadlines in UsageCore and maintain spec references in code.
- III. Use only received observations and existing configuration. Use the demo for all screenshot data.
- IV. Run builds and tests through the Makefile.
- V. Update demo coverage, screenshot assets and site copy as detailed below. Capture and site publication follow the project authorization and review process.

## Project Structure

- `Sources/UsageCore/Bar` holds preference and headline selection, level evaluation, text and countdown scheduling data.
- `Sources/UsageCore/Config/Configuration.swift` owns the global checkbox.
- `Sources/AgentTacho/App.swift`, `DropdownView.swift` and `MenuBarSettingsTab.swift` render the computed results and schedule visual updates.
- `Sources/DemoMode`, `Resources/demo/default.json` and `Tests/DemoModeTests` exercise a threshold switch and a model countdown.
- `Tests/UsageCoreTests` checks ranking, fallback, rendering, timer boundaries and configuration round-trips.

## Design

1. Preserve the existing preferred-window rules and use them for the selected row and click actions. Rank the effective ordered windows once per account and share the selected result and level between the bar and section header. Retain the winning row index for Codex responses with repeated names.
2. Use the owner's existing threshold rule and the actual usage or reached flag to decide countdown eligibility. Where rounding can produce display text of 100% before a real limit, retain a percentage. Use the unrounded usage to break severity ties. Keep the existing marker visibility rules and source their input from the winner.
3. Compute a countdown from a supplied presentation date. Let the bar layout report its next deadline and have the app cancel and re-arm one presentation-only task as snapshots, settings or time change. Keep snapshot timestamps for group and budget state and for the existing measurement paths. Use the same presentation date in the dropdown and support draft previews when the live checkbox is off.
4. Save `showResetCountdown` with the existing Menu Bar settings lifecycle. Keep the new control inside the current Settings screenshot crop. Use a standard macOS checkbox and readable VoiceOver labels. [Apple Toggles](https://developer.apple.com/design/human-interface-guidelines/toggles) and [Apple VoiceOver](https://developer.apple.com/design/human-interface-guidelines/voiceover).
5. Update the older spec clauses and user docs, write demo tests and update site copy. Verify with `make test`, `make test-release` and `make app-demo`. The console build verifies the SwiftUI wiring. The screenshots and walkthrough verify it visually.

## Screenshots and website

| Item | Work |
| --- | --- |
| Shots that change | `menubar`, `menubar-settings`, `glance`, `same-provider` and other crops showing changed Claude rows, in both appearances. Refresh the social card if it uses the changed menu bar shot. |
| New shots | None for this feature. Add a candidate entry and pair it when the site has a second ready candidate. |
| Demo scenario | First Claude account shows a threshold override. Second Claude account shows a reached Fable reset countdown. Coverage asserts the winner and countdown alongside the retained preferred row. |
| Website copy | Update the existing Usage at a glance and Your bar, your way cards, their alt text, and the card candidates list. Check the comparison data for a now-stale usage description. |
| Capture and publication | Use the capture script with the maintainer's permission for the desktop changes. Review all changed shots. Link the site PR from the app PR at submission. |

## Publication checklist

- [x] Captured all 18 demo screenshots with desktop permission.
- [x] Reviewed the light and dark screenshots for readable crops and English formatting. Regenerated the menu bar social card.
- [x] Validated the final site assets and prepared the linked [website pull request](https://github.com/AgentTacho/agenttacho.github.io/pull/39).

## Post-design constitution check

The design preserves the provider, config and release boundaries. Every behavioral decision is testable in UsageCore. Demo screenshots and the linked site change are publication requirements.
