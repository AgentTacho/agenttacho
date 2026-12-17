# Data Model: OpenCode 2.x Reader

| Value | Meaning | Lifecycle |
| --- | --- | --- |
| Database layout | `v1` or `two_x`, detected from table kinds at every read; `v1` wins when both sets of tables exist | Stored per database file in the reader's state; a change resets the state |
| Usage record | The unchanged record of spec 006 FR-007, fed from either layout with the same fields and attribution | Built once per completed assistant message, kept in the accumulated per-database state |
| 2.x row selection | `session_message` rows of type `assistant`, joined to `session_v2` for the session folder, selected by `time_updated` against the watermark | Re-selected while incomplete or changed; dropped when deleted or the layout changes |
| Incomplete id set | Message ids whose row lacks `time.completed` | Re-examined on every refresh until the row completes, in both layouts; cleared on layout change |
| Incremental state | Per database: watermark, ids at the watermark, accumulated messages, wildcard stamp, detected layout | Reset when the detected layout changes; otherwise preserved across refreshes |

Timestamps in both layouts count milliseconds. The `data` JSON of a 2.x assistant row carries `time.completed`, `tokens` (`input`, `output`, `reasoning`, `cache.read`, `cache.write`), `model.id` and `model.providerID`; the record builder adds reasoning to output and carries cache read and write separately (spec 006 FR-008b). `session_v2.directory` supplies the session folder; a missing session row keeps the message with no folder.
