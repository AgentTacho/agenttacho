# OpenCode 2.x Database Contract

What `OpenCodeSource` reads from an OpenCode 2.x `opencode.db`, next to the v1 layout it already reads (spec 047 FR-001, FR-002, FR-008).

## Detection

- v1 layout: `message` and `session` are ordinary tables (checked first; wins when both layouts' tables exist).
- 2.x layout: `message` is absent, `session_v2` and `session_message` are ordinary tables.
- Neither: the read fails like an unreadable database (stale values, diagnostic log line).
- Views and virtual tables never pass; `session_part` is never read.

## Tables read

```sql
SELECT m.id, m.session_id, m.type, m.time_updated, m.data, s.directory
FROM session_message m LEFT JOIN session_v2 s ON s.id = m.session_id
```

- `session_message.type = 'assistant'` selects usage rows; `user` and `idle` rows are ignored.
- `time_created` and `time_updated` count milliseconds, as in v1 (verified against v2.5.1 databases; see research.md).
- `session_v2.directory` (not null in real databases) supplies the session folder. A message without a session row still counts, with no folder.

## Assistant `data` JSON keys

Real 2.x assistant rows carry no `role` key (verified against the four v2.5.1 profile databases, 2026-12-16: `json_extract(data, '$.role')` is null for all 16 assistant rows), so `session_message.type` alone selects them (FR-008) and the shared `OpenCodeSource.parse` applies its `role` gate to v1 rows only (spec 006 FR-009).

| Key | Meaning for the record |
| --- | --- |
| `time.completed` | Completion time; absent while a message streams, which keeps the row in the incomplete set (FR-004) |
| `tokens.input`, `tokens.output`, `tokens.reasoning`, `tokens.cache.read`, `tokens.cache.write` | Token mapping of spec 006 FR-008b: reasoning is added to output, cache read and write are carried separately |
| `model.id` | Model id, normalized by the existing rules (spec 006 FR-020a) |
| `model.providerID` | Provider hint for the existing matching rules (spec 006 FR-012) |
| `cost` | Ignored, like v1 (spec 006 FR-019) |

Keys not listed here (`agent`, `content`, `finish`, `native`, `rawFinish`, `snapshot`, `time.created`, `time.firstToken`, `time.streamed`, `model.variant`) are not read.
