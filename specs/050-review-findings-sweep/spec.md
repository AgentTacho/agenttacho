# Feature Specification: Settings and Reminders Are Never Lost Silently

**Feature Branch**: `050-review-findings-sweep`

**Created**: 2026-12-22

**Status**: Draft

**Input**: User description: "Settings and reminders are never lost silently (batch 1 of the review findings sweep, brainstorm 51). Nine deep-review findings in three stories: settings survive hand edits and broken files, notifications are neither missing nor false, and the diagnostic log can answer why."

This feature fixes nine review findings and adds no new capability. It amends these requirements; every rule not named here stays as it is:

| Amended | Change | By |
|---|---|---|
| Spec 012 FR-002 (and the same switches of specs 011, 014, 033 and 046) | adds what a value of the wrong type means: the default, instead of an invalid file as the code has it today | FR-008 |
| Spec 014 FR-010 | the log also records silent decisions | FR-019 |
| Spec 015, window reset definition | an earlier window end is no longer ignored for Claude accounts | FR-012 |
| Spec 017 FR-003 | more configuration changes discard a budget's observations | FR-010 |
| Spec 027 FR-010 | Settings keeps every setting it did not change, not only the headline choice | FR-001 |
| Spec 008 FR-005 to FR-008 | the placement rules start from the order in the file | FR-002 |
| Spec 033 FR-014, FR-016 | a reminder is recorded once the system accepted it, and is tried again after the next launch until then | FR-014, FR-015 |
| Spec 044 FR-025 (and the same lines of budgets with an amount and accounts without one) | the line is also written when there are no values | FR-016 |

**Terms.** A **hand edit** is any change of `config.json` made outside AgentTacho. A **broken file** is a `config.json` that exists but cannot be read, decoded or validated; a missing file is not a broken file, but a symbolic link whose target does not exist is. The **window's starting point** is the configuration the Settings window last loaded or saved. The **placeholder configuration** is the default one AgentTacho runs on when the file was already broken at launch.

## Clarifications

### Session 2026-12-22

Answered with the recommended option by the autonomous pipeline (`--ask never`); the maintainer decisions are listed under Assumptions.

- Q: How are manual prices compared when the same model appears more than once in a list? → A: The whole price list then counts as one setting; otherwise prices are compared by model (FR-002).
- Q: What happens to the saved order of bar entries when both sides add or move entries? → A: The window's order wins only when the user reordered entries there. Otherwise the file's order is kept, and additions, moves and removals made in the window are placed into it by the existing rules of spec 008 (FR-002).
- Q: Is an edit that waits for a broken file applied on its own once the file is repaired? → A: Yes, at the first refresh with a valid file, because the window always applies changes on its own (FR-006).
- Q: Which baseline does Undo compare with, and what if the same setting was changed by hand since? → A: The state right after the change it reverts. A setting whose value in the file is no longer that one keeps the file's value, because Undo must not remove a change it did not make (FR-005).
- Q: Do observations survive for budgets the changed account does not belong to? → A: No. Records can move between any two accounts, so all budgets start again (FR-010).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Settings survive (Priority: P1)

A user edits `config.json` by hand, for example to add an account, and changes something else in the Settings window. Both changes are kept. If the file has a mistake, AgentTacho says so and never replaces the user's file with its own idea of the configuration.

**Why this priority**: today any change in Settings can silently delete work the user did in the file, up to the whole configuration when the file was broken at launch. Nothing brings it back.

**Independent Test**: change `config.json` with a text editor while AgentTacho runs, change another setting in the Settings window, and compare the file with both changes.

**Acceptance Scenarios**:

1. **Given** AgentTacho runs with the Settings window open and no unapplied edit, **When** the user adds an account in `config.json` and then changes the refresh interval in Settings before the next refresh, **Then** the file holds the new account and the new interval.
2. **Given** an edit in Settings that is not applied yet, **When** a refresh picks up a hand edit of another setting, **Then** the window shows the hand-edited value and applying the edit keeps it.
3. **Given** the user changed the level color by hand to one value and in Settings to another, **When** Settings applies its change, **Then** the value from Settings is in the file and one log line names the setting.
4. **Given** the user changed account A by hand and account B in Settings, **When** Settings applies its change, **Then** both changes are in the file.
5. **Given** a `config.json` with a syntax error, **When** the user changes anything in Settings, **Then** the file stays byte for byte as it was and the "Not applied" line shows the read error.
6. **Given** a `config.json` that was already broken when AgentTacho started and a user who starts AgentTacho at login, **When** the first refresh finishes, **Then** AgentTacho is still a login item; **When** the file is repaired, **Then** the next refresh uses it and sets the login item to what the file says.
7. **Given** `"showLevelSymbols": "yes"` in the file, **When** AgentTacho loads it, **Then** all other settings are in effect, level symbols are off (the default), and one log line names the key.
8. **Given** a change made in Settings and a later hand edit of another setting, **When** the user chooses Undo, **Then** only the Settings change is reverted and the hand edit stays.

---

### User Story 2 - Notifications and markers are right (Priority: P2)

A user gets the threshold notifications and free reset reminders they asked for, also after switching to another login or after answering the notification prompt late, and does not see a "burning fast" marker because of a settings change.

**Why this priority**: a missing notification defeats its purpose, and the user cannot notice that it is missing. The false marker corrects itself within an hour.

**Independent Test**: feed observations and configuration changes in the described order and compare the notifications, the marker and the stored reminder record.

**Acceptance Scenarios**:

1. **Given** a budget with observations of the last 30 minutes, **When** the user adds a session directory whose usage raises the budget's spend, **Then** the jump does not count as recent fast use, so it causes no "↑" by itself; recent use can cause "↑" again once 15 minutes of new observations show it. ("↑" from the average since the window started, spec 017 FR-005, is unaffected.)
2. **Given** a Claude account whose weekly window ends on Friday, **When** the user signs in to another login in the same directory whose window ends on Wednesday at 70% with a threshold of 80%, **Then** no notification is sent at the switch, and one is sent when the new window reaches 80%.
3. **Given** a Codex account whose observations change between two known window ends, **When** the earlier end is observed, **Then** it is ignored as before and the log says so once.
4. **Given** a free reset that expires within 24 hours and a notification prompt that is still open, **When** AgentTacho quits before the prompt is answered, **Then** the reminder is sent after the next launch once permission is granted, if the reset has not expired by then.
5. **Given** a reminder the system accepted, **When** AgentTacho is started again, **Then** the reminder is not sent again.
6. **Given** notifications are denied for AgentTacho, **When** several refreshes run, **Then** the undelivered reminder adds at most one "queued" and one "not sent" line in that run, not one per refresh.

---

### User Story 3 - The log can answer "why?" (Priority: P3)

A user or the maintainer reads the diagnostic log to find out why a value, a setting or a notification is not what they expected, and finds a line for each silent decision.

**Why this priority**: it helps only after something already looks wrong, but without these lines the question cannot be answered.

**Independent Test**: produce each situation once and look for exactly one matching line.

**Acceptance Scenarios**:

1. **Given** a group whose amount was removed since the last successful read, **When** the usage records cannot be read, **Then** the refresh still logs one line for the group, saying that there are no values.
2. **Given** a valid hand edit of `config.json`, **When** AgentTacho picks it up, **Then** one log line says that the configuration was reloaded.
3. **Given** the display direction is "remaining", **When** any setting is saved from Settings, **Then** the save line names the direction.
4. **Given** a sign-in that already fails at the first refresh after launch, **When** that refresh finishes, **Then** one log line says that no notification is sent because it was failing from the start; the next refresh with the same result adds no such line.

### Edge Cases

- **Both sides removed or changed the same account or group**: the Settings side wins as a whole, so an account deleted in Settings stays deleted although it was edited by hand, and an account edited in Settings comes back although it was deleted by hand. Each case is logged like any other conflict.
- **The combined configuration is not valid** (for example, the hand edit removed the group a Settings change adds an account to): nothing is written, and "Not applied" names the problem. A file with an invalid pattern loads but blocks every save from Settings until it is corrected, as spec 038 FR-008 requires.
- **The headline choice of an account**: always the one in the file, as spec 027 FR-010 requires, and never a conflict.
- **The file is missing while AgentTacho runs**: a Settings change starts from the last valid configuration and writes the file again, as today. A headline click still does not write a missing file. When no valid file was read or written in this run (broken at launch, then deleted), a Settings change is refused like for a broken file; the next launch creates the default file. When the default file could not be written at first launch, a Settings change tries to write it again, as today: there is no user file to protect.
- **The file is broken at launch, the user edits in Settings, then repairs the file**: the window restarts from the file. Edits to accounts and groups that exist only in the placeholder configuration are discarded, so the placeholder account never ends up in the user's file. Other pending edits are applied on top.
- **The file is broken when the Settings window closes**: the unapplied edit is lost, as for every "Not applied" edit today. The file is untouched.
- **A hand edit that changes nothing in effect** (formatting, order of keys, unknown keys): it is no conflict and no reload. The next save writes the file in AgentTacho's format, as today, so unknown keys and formatting are not kept.
- **`config.json` is a symbolic link**: hand edits of its target are noticed like edits of a regular file, and a save writes the target and keeps the link.
- **The file became readable again without being edited** (for example, its permissions were fixed): the next read succeeds although the modification date did not change.
- **Undo while an edit is pending or not applied**: Undo reverts the last applied change and drops the pending edit, as today.
- **The hand edit is written while AgentTacho saves**: the file is read and written in one step within AgentTacho, which leaves a gap of milliseconds that no file lock covers. This gap is accepted.
- **A login switched back and forth in one Claude directory**: each switch to an earlier window end records a baseline silently; a switch to a later end counts as a window reset as today (spec 015 FR-001), so thresholds already exceeded notify once for that switch.
- **A 3-day reminder that was never accepted when the 24-hour range starts**: only the 24-hour reminder is sent.
- **The system refuses a reminder with an error**: it is not recorded, the error is logged as today, and the reminder is tried again after the next launch.
- **The reminder switch is off when a step falls due, or is turned off while a reminder waits for permission**: the step counts as delivered, as spec 033 FR-017 says. Turning the switch on again does not bring it back.
- **The app ends in the moment between the system accepting a reminder and recording it**: the reminder can be sent a second time after the next launch. A duplicate is preferred over a loss.

## Requirements *(mandatory)*

### Functional Requirements

**Settings survive**

- **FR-001**: Applying a change from the Settings window MUST start from the configuration in the file at that moment. Every setting the user did not change in the window, compared with the window's starting point, MUST keep the file's value. For a symbolic link, the target's content and modification date count, and a save MUST write the target and keep the link.
- **FR-002**: Settings MUST be compared one by one at the top level of the configuration. Accounts, groups and manual prices MUST be compared entry by entry (accounts and groups by their id, manual prices by the model they apply to), so changes to different entries never conflict. Accounts MUST be compared without their headline choice, for Undo too; it always comes from the file (spec 027 FR-010). When an id or a model appears more than once in one of the compared lists, that whole list counts as one setting. An order (the list order of accounts and of groups, and the saved order of the bar) counts as changed in the window only when the user reordered entries there, that is, when entries present both at the starting point and in the window have another relative order. Otherwise the file's order MUST be kept, and additions, moves between groups and removals made in the window MUST be placed into it by the rules of spec 008 FR-005 to FR-008. Entries an order does not name are kept and go last.
- **FR-003**: When a setting or entry was changed both in the file and in the window to different values, the window's value MUST win, and the log MUST record one line per save that names the affected settings, the ids of the affected accounts and groups, and the models of the affected prices, without their values.
- **FR-004**: A hand edit picked up by a refresh while the window holds unapplied edits MUST be taken over into the window for every setting and entry the user did not change there. For a setting or entry changed on both sides the window MUST keep its value, and the conflict MUST still be logged, once, by the save that applies it. Whichever read first finds a valid file after the placeholder configuration, edits to accounts and groups that exist only in the placeholder configuration, and references to them, MUST be discarded; other pending edits stay.
- **FR-005**: Undo in the Settings window MUST revert only the change made in the window: it is the reverse of that change on top of the configuration in the file. A setting or entry whose value in the file differs from the state right after the reverted change MUST keep the file's value (FR-003 does not apply), and the log MUST name it as not reverted. When an order in the file is still the one right after the reverted change, Undo MUST restore the order from before that change exactly, including the positions of restored accounts, groups and members (spec 008 FR-014, spec 009 FR-012). Otherwise the file's order is kept and restored entries are placed by FR-002.
- **FR-006**: AgentTacho MUST NOT write a broken file. Applying a change MUST then fail with the read error in the "Not applied" line, and the edit MUST stay in the window. After a failed read, the file MUST be read again at the next refresh, Settings change or headline click, whatever its modification date. At the first refresh at which the file is valid and the combined configuration passes the checks, a waiting edit or Undo MUST be applied by its own rule (FR-003 or FR-005) without another action by the user, and the message MUST disappear from the window. This holds for every refused save, not only for a broken file. The combined configuration MUST pass the checks for saving (spec 038 FR-008) before it is written; two accounts sharing the default directory do not refuse a save when the file already has them, or when Undo restores a state that had them (spec 034 FR-006a).
- **FR-007**: While AgentTacho runs on the placeholder configuration, it MUST NOT change its login item and MUST NOT remove entries of the reminder record (spec 033 FR-016) because their account is missing. The login item MUST be brought in line with the configuration at the first refresh with a valid file.
- **FR-008**: A value that is not a boolean, null included, for `showsRunOutMarker`, `showLevelSymbols`, `showResetCountdown`, `notifySignInProblems` or `notifyFreeResetExpiry` MUST be read as the key's default (on, off, on, on, on) with one log note that names the key and the default used. It MUST NOT make the file invalid. The next save replaces the value with the one in effect, or leaves the key out where the default is not stored. A missing key behaves as today, without a note.
- **FR-009**: `docs/configuration.md` MUST describe the five keys with their defaults, the rule of FR-008, and what happens when the file is edited by hand while Settings is used (FR-001, FR-003, FR-006).

**Notifications and markers are right**

- **FR-010**: A configuration change that can alter which usage records count for any budget MUST discard the burn rate observations of all budgets at the first refresh that uses the new configuration. These are: an account added or removed; an account's type, harness, Claude Code directory, Codex home, additional session directories, session kind, condition or custom marker; and the OpenCode directories. Directories MUST be compared as they take effect, so an empty field and the default directory are equal. Changes that only affect display, notifications, live limits, the refresh interval or names MUST NOT discard them. The rules of spec 017 FR-003 stay in effect.
- **FR-011**: Observations of plan windows MUST NOT be discarded by FR-010.
- **FR-012**: For a Claude account, a known window end that is earlier than the recorded known end by more than the tolerance of spec 015 (120 seconds) MUST record a new baseline without a notification. Later crossings in that window notify as usual.
- **FR-013**: For a Codex account, an earlier known window end MUST stay ignored as in spec 015.
- **FR-014**: A step of a free reset reminder MUST be recorded as delivered only when the system accepted the notification, or when the step fell due while the switch was off (spec 033 FR-017). Turning the switch off while a step waits for permission MUST record that step as delivered at that moment and remove it from the queue. Recording the 24-hour step MUST record the 3-day step of the same expiry time too.
- **FR-015**: A step that was not accepted (permission denied, permission not decided before AgentTacho quit, an error from the system, no app bundle) MUST NOT be recorded, MUST NOT be attempted again in the same run (at most one "queued" and one "not sent" line), and MUST be attempted again after the next launch while its range (spec 033 FR-014) still applies.

**The log can answer "why?"**

- **FR-016**: Each refresh MUST log exactly one line for every configured group and every token-based account with an own budget, with or without an amount. When there are no values for it, the line MUST name it as usual and say that there is no data.
- **FR-017**: When AgentTacho takes over a changed, valid file, the log MUST record one line that the configuration was reloaded, with the number of accounts and groups. This MUST hold whether a refresh, a change in Settings or a headline click read the file. The first load after launch and AgentTacho's own saves are not reloads; the first valid read after a broken file is. Any other read that leaves the configuration equal adds no line.
- **FR-018**: The log line of a save from Settings MUST name the display direction in effect.
- **FR-019**: The log MUST record one line with the account id and the health when a sign-in problem leads to no notification because it was already failing at the first result (baseline), because an expired sign-in is still inside its delay (once per episode), or because a result was ignored after a directory change (once per change).
- **FR-020**: An earlier window end MUST be logged with the account's name and the window's name: for Claude when the new baseline is recorded, for Codex once per run for each recorded window end.
- **FR-021**: The lines of FR-017 to FR-020 MUST NOT repeat at every refresh while nothing changes. The parts this feature adds to the log MUST NOT contain credential data, and no setting's value other than the display direction and the defaults of FR-008.

**General**

- **FR-022**: Combining configurations, deciding what discards observations, baselines, the reminder record and the wording of the log lines MUST be decided by tested core logic; the user interface only calls it (constitution II).
- **FR-023**: The amended requirements in the table above MUST carry a note that points to this spec.

### Key Entities

- **Window's starting point**: the configuration the Settings window last loaded or saved; what "changed in the window" is measured against.
- **Placeholder configuration**: the default configuration in effect while a file that was broken at launch has not been read successfully.
- **Conflict**: a setting, account, group or manual price changed on both sides to different values; named in the log by its key or id.
- **Reminder record**: the delivered steps per account and expiry time (spec 033 FR-016), now written on acceptance.
- **Attempted steps**: the reminder steps tried in this run, kept in memory only.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: For every top-level setting, a hand edit of one setting followed by a Settings change of another leaves both in the file, in 100% of the tested pairs.
- **SC-002**: In no tested case does AgentTacho change a broken file; its content is identical before and after a Settings change, a headline click, a refresh and a relaunch.
- **SC-003**: A file with a wrong type in any one of the five switches loads with all other settings in effect.
- **SC-004**: None of the configuration changes listed in FR-010 produces recent fast use (spec 017 FR-004) on a budget by itself.
- **SC-005**: After a switch to a login whose window ends earlier, the first threshold crossing in the new window is notified.
- **SC-006**: A due reminder is accepted by the system at most once in ordinary operation, and it is attempted once in every run until it is accepted or expired.
- **SC-007**: Each situation of FR-016 to FR-020 can be told from the log alone; an hour of unchanged refreshes adds none of the lines of FR-017 to FR-020.
- **SC-008**: Without hand edits, everything a user sees in Settings, the bar and the dropdown is unchanged.

## Assumptions

- The maintainer decided on 2026-12-22: Settings refuses to save over a broken file (and so can no longer repair one), the Settings change wins a conflict, the five switches fall back to defaults, the different treatment of Claude and Codex in FR-012 and FR-013, and the retry at the next launch.
- `startAtLogin` keeps its strict type check: guessing a default would change the login item.
- A change to an account conflicts as a whole account. Merging two changes inside one account is out of scope; the headline choice is the only exception.
- FR-010 discards the observations of all budgets, because a change to one account can move records to or from any other. The cost is that "↑" from recent use is unavailable for 15 minutes after such a change.
- Claude window ends come from a single source, so an earlier end means another login or a correction by the service. Codex has a live and a local source that can alternate.
- There is no visible change besides the text of "Not applied" for a broken file, so no screenshot and no website copy changes.
- Other effects of running on the placeholder configuration (such as the automatic update check being on) are out of scope, and so are the other findings of brainstorm 51.
