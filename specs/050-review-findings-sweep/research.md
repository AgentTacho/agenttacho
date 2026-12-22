# Research: Settings and Reminders Are Never Lost Silently

All unknowns were answered from the code at `1b6c304c`; there is no new technology.

## R1. How to combine the window and the file

**Decision**: a three-way merge per top-level field with a base: equal to the base on one side means the other side's value is taken; different on both sides is a conflict that a policy decides. Accounts, groups and manual prices merge per entry by `id` or `model`.

**Rationale**: `ConfigStore.update { ... }` already solves this for one field (headline click). A list of field descriptors (name, equality, copy) covers all fields; a test compares the list with the stored properties of `Configuration` through `Mirror`, so a new field cannot be forgotten.

**Alternatives considered**: merging the JSON objects (would keep unknown keys, but conflicts and validation need the typed model, and spec 001's contract says only known keys are written); refusing to save when the file changed (loses the user's time and gives them a conflict to solve by hand).

**Equality is stored equality.** Some values live only in memory, for example a token-based account's condition kept while "Directory only" is chosen. After a hand edit the decoded file lacks them, which would look like a change. All comparisons (settings, entries, reload detection) therefore use the stored form: the encoded value with sorted keys, per setting and per entry. It is not decoded again, because decoding drops input that the checks for saving must refuse (a refused directory entry, a blank condition). When the stored forms of file and window are equal, the window's in-memory value is kept.

**Prices** are keyed by `PriceTable.canonicalModel`, as Settings matches them, also for the check for repeated models.

## R2. Undo

**Decision**: an undo step stores the pair (`before`, `after`): the file's configuration right before the write with waiting undos applied, and the configuration written. Reverting merges with base `after`, window `before`, and the policy "file wins". Steps waiting to be applied are kept in order, so two quick undos both count.

**Rationale**: today the step stores only the whole previous configuration, which would remove hand edits made since. Taking `before` from the merged file instead of from the window keeps hand edits that were merged in by the same save.

**Alternatives considered**: clearing the undo stack on a hand edit (simple, but Undo silently stops working).

## R3. Order

**Decision**: if the file's order equals the base's, the window's order is taken as it is (this keeps today's results without hand edits, and exact Undo). Otherwise, if the user reordered in the window, the window's order wins; if not, the file's order is the base and `reconcilingArrangement(previous: file)` places the window's additions, moves and removals. "Reordered" compares the relative order of entries present in both; for members, of accounts in the same group in both.

For a Settings change the first rule needs the file's entries and group members to equal the base's too; for Undo comparing the stored value is enough, because exact restoration needs it. "Reordered" compares resolved orders (`arrangedEntries`), since the stored value can be nil.

**Rationale**: `reconcilingArrangement` already implements spec 008 FR-005 to FR-008 and spec 009 FR-011; calling it with the file as `previous` gives these rules for the merged configuration. A plain field comparison would treat every added account as a reorder.

## R4. Reading the file reliably

**Decision**: `loadLocked(force:)`. Without `force` the modification date shortcut stays, but only when the last read succeeded. With `force` (Settings change, headline click) the bytes are always read; when they equal the bytes last read or written and there is no error, the known configuration is returned without notes and the new modification date is stored, so the next refresh does not parse the file again. The byte comparison applies to forced reads only; a refresh that sees another date reads and notes as today. Paths go through the link's target; a link without a target is a broken file.

**Rationale**: the shortcut stores the date before reading, so a file that became readable without an edit stays broken forever. Comparing bytes avoids repeated load notes on every Settings change.

**Alternatives considered**: `DispatchSource` file watching (immediate pick-up, but a new mechanism with its own failure modes; the refresh already picks up edits).

## R5. The placeholder configuration

**Decision**: `ConfigStore` exposes `state` (configuration and `isPlaceholder`) read under one lock. The flag is set when `makeDefault` stands in for a broken file and cleared by the first valid read or write. A missing file at first launch is not a placeholder: the default is written and is the user's configuration.

The app keeps the pair as one value, taken from the store together. A headline click that repairs the read keeps the app's flag with the configuration it still displays; the next refresh brings both. The session reads the app's current pair, not the argument of a change callback, which can be older.

**Uses**: the login item is reconciled at the first non-preliminary snapshot with `isPlaceholder == false`; the reminder tracker keeps records of unknown accounts while it is true; the session drops edits to entries of the placeholder when the first valid configuration arrives, in whichever call that happens.

## R6. Retrying a refused change

**Decision**: while the window shows a problem, every published refresh result triggers another apply attempt. Nothing is written when it fails again. The attempt is skipped while a delayed apply of the window is pending, so half-typed input is not applied early. The decision is a function of `SettingsSession`.

**Rationale**: covers a repaired file, a corrected pattern and a combination that became valid, without a separate trigger for each. `onChange(of: model.configuration)` alone would miss a file repaired to the same content.

## R7. What decides which records count

**Decision**: a value `RecordSources` built from the configuration: the OpenCode directories, and per account id the account type, harness, effective main directory, trimmed additional directories, session kind, effective condition and custom marker. The coordinator keeps the last one and discards all budgets' observations when it differs, through the same path as a price change.

**Rationale**: `needsRefresh` contains more (interval, week fallback, live limits, budgets), which must not discard. A separate small value states the rule in one place and is easy to test. The custom marker counts only for subscription accounts; token-based accounts do not store one. Accounts are compared by id, not by position, because attribution does not depend on list order.

## R8. Earlier window end

**Decision**: `WindowChange.older` becomes a re-baseline for the subscription scope and stays ignored for the Codex scope. The tracker only sees entries with a successful status (`entry.state.isOk`) for Claude, so stale or saved values cannot cause a re-baseline.

**Consequence**: switching back to the first login is a later end, which is a window reset (spec 015 FR-001) and can notify again. The spec accepts this.

## R9. When a reminder is delivered

**Decision**: the tracker keeps three sets: `delivered` (persisted), `attempted` (this run) and `waiting` (emitted, no outcome yet). The presenter reports an outcome per alert: accepted, failed or switched off. Only `accepted` and `switched off` reach `delivered`. When the tracker sees the switch off (snapshot or saved configuration), it settles all waiting steps and emits an event that removes them from the queue.

**Rationale**: `UNUserNotificationCenter.add` reports acceptance in its completion handler; that is the closest observable point to "shown". The tracker stays pure; the presenter only maps system results to outcomes.

**Alternatives considered**: persisting the queue (more state, same result, because the next launch emits the step again anyway).

## R10. Log notes of the trackers

**Decision**: the threshold and credential trackers collect notes and hand them out once with `takeNotes()`, like `ConfigStore.takeLoadNotes()`. Their event types stay as they are.

**Rationale**: a silent decision has no notification; adding it to the event enums would force every consumer to handle non-events.

## R11. Lines without data

**Decision**: in the coordinator's existing loops, an owner without an entry logs `<label> (<period>): no data` instead of being skipped. Label and period are the ones of the normal line.

## Deviations

Decisions of the implementation that differ from the design documents, each the smallest change that satisfies spec.md.

- **The conflict `arrangement` needs a change in the file** (contracts/settings-merge.md "Saved order", rule 2). The contract names it whenever file and window resolve to different orders, which is also the case when the file only gained an account. FR-003 speaks of a setting changed on both sides, so the conflict is named only when the file's order was changed (another stored order, or entries of both in another relative order) and the result does not keep it.
- **Undo names an order it cannot revert** (rule 3 is silent about it). FR-005 asks the log to name every setting that keeps the file's value, so a reverted reorder whose order was changed by hand since is named `arrangement`.
- **Rule 1 of the saved order also compares the resolved orders.** Without a stored order, a reordered account list in the file changes the default order while the stored value and the entries stay equal; the window's complete order would have replaced it.
- **The store keeps unstored values when it reads the file** (research R1). An account stored the same as the known one keeps its in-memory value at the read, not only in the merge, so an undo step's `before` has it too and Undo is exact.
- **Closing the window discards a refused change explicitly** (`SettingsSession.discardEdits`, not in data-model.md). SwiftUI keeps the state of a closed Settings window, and the retry after a refresh (R6) would then write an edit that the spec's edge case calls lost. The walkthrough showed that `onDisappear` does not come either, so the view watches the window's close event (`NSWindow.willCloseNotification`).
- **A dropped reminder carries a typed reason** (`PendingNotificationQueue.DropReason`) instead of a text, so the outcome (`failed` or `switchedOff`) follows from it. The log texts are unchanged.
