# Contract: Log Lines

Additions to the diagnostic log. `<...>` are placeholders; user-chosen names are clipped like load notes where they come from the file.

| Source | Line | When | FR |
|---|---|---|---|
| `config` | `<key> is not a boolean, using <true\|false>` | a refresh that reads the file, or a forced read of changed bytes | 008 |
| `config` | `configuration reloaded: <n> account(s), <m> group(s)` | changed content took effect, or the first valid read after a broken file (not after a missing one) | 017 |
| `config` | `saved from settings: ..., direction <used\|remaining>` | existing save line, extended | 018 |
| `config` | `changed in the file and in settings, kept the settings value: <names>` | a save with conflicts | 003, 004 |
| `config` | `not reverted by undo, changed in the file since: <names>` | an undo with conflicts | 005 |
| `config` | `settings change not applied, dropped with the window: <kind of problem>` | the Settings window closes on a change that was refused | 006, 021 |
| `refresh` | `group <name> (<period>): no data` and the same for `account budget`, `no limit`, `no limit group` | every refresh without values for that entry | 016 |
| `notifications` | `window moved earlier, new baseline without a notification: <account> <window>` | Claude, once per move | 012, 020 |
| `notifications` | `earlier window ignored: <account> <window>` | Codex, once per run and recorded window end | 013, 020 |
| `notifications` | `credential not sent (already failing at the first result): <account id> <kind>` | once per baseline | 019 |
| `notifications` | `credential not sent (expired, waiting for the delay): <account id> expired` | once per episode | 019 |
| `notifications` | `credential not sent (result from before the directory change): <account id> <kind>` | once per change | 019 |
| `notifications` | `not sent (switch off): <reminder>` | a waiting reminder dropped by the switch | 014 |

**Names**: the key of a single setting, `account <id>`, `group <id>`, `price <model>`, `arrangement`; joined with `, `, sorted. At most 20 names, then `and <n> more`.

**Kinds**: the raw values the credential lines use today.

No line contains a setting's value besides the direction and the default used, and none contains credential data.
