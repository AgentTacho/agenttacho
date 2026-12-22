# Contract: Combining the Settings Window with the File

Inputs: `base` (what the window started from), `window` (what the window wants), `file` (what is on disk now), `policy`.

"Same", "changed" and "equal" compare stored forms (research R1).

## Single settings

| window vs base | file vs base | Result | Conflict |
|---|---|---|---|
| same | any | file | no |
| changed | same | window | no |
| changed | changed, equal to window | that value | no |
| changed | changed, different | `windowWins`: window, `fileWins`: file | yes |

Single settings: `version`, `refreshIntervalSeconds`, `openCodeDirectories`, `weekFallback`, `alignmentAccountId`, `startAtLogin`, `levelColor`, `showLevelSymbols`, `showResetCountdown`, `showsRunOutMarker`, `notifySignInProblems`, `notifyFreeResetExpiry`, `checksForUpdates`, `adaptiveRefresh`, `displayDirection`, `dropdownTheme`, `seasonalAnimations`.

## Entries (accounts by id, groups by id, prices by canonical model)

The same table per entry, where "absent" is a value: an entry can be added, removed or changed on each side. A list with a repeated id or model on any side counts as one single setting.

Accounts are compared after taking the headline choice of the file's account with the same id into `base` and `window`; it is never a conflict and always comes from the file.

## List order (accounts, groups, prices)

1. The file's order of ids equals the base's: the window's order.
2. `windowWins` and the ids present in both base and window have another relative order: the window's order.
3. Otherwise the file's order.

Entries the chosen order does not contain follow at the end, in the other side's order.

## Saved order of the bar (`arrangement`)

1. The file's value equals the base's, and for `windowWins` also its entries and group members do: the window's value.
2. `windowWins` and the user reordered (top-level entries in both, or members of the same group in both, have another relative order in the resolved orders): the window's value; a conflict named `arrangement` unless file and window resolve to the same order.
3. Otherwise the file's value, then `reconcilingArrangement(previous: file)` on the combined configuration.

## Placeholder

When `base` is the placeholder configuration, its accounts and groups are removed from `base` and `window` first, `alignmentAccountId` goes back to the base's value when it names one of them, and references in the window's arrangement are dropped.

## Properties that tests check

- `merge(b, w, b) == w` and `merge(b, b, f) == f` for both policies (headline choices from the file).
- A hand edit of any one setting and a window change of any other are both in the result.
- `merge(after, before, after, fileWins) == before`, including the order.
- All of the above also hold when `file` went through encoding and decoding and `window` holds values that are not stored.
