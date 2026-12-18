# Contract: Diagnostic log line of a Claude Code refresh

`~/Library/Logs/agenttacho/usage.log`, one line per refresh of the `sessionLogs` source (spec 037 FR-012, amended by spec 048 FR-004).

## Before spec 048

```text
directories read %ld, files seen %ld, re-read %ld (%ld bytes), records since collection start %ld, profile named %ld, none %ld, %.3f s[, cpu %.1f s][, scanner errors: ...]
```

## After spec 048

```text
directories read %ld, files seen %ld, re-read %ld (%ld bytes), records since collection start %ld, profile named %ld, inherited %ld, none %ld, %.3f s[, cpu %.1f s][, scanner errors: ...]
```

The three profile counts are disjoint buckets over the files read in the refresh:

- `named`: the file's own `api-request-shape` lines named a configured directory.
- `inherited`: the file's own lines named none and its profile came from its parent session file.
- `none`: neither; the rule step decided.

Nothing else of the line changes; the optional segments (`cpu`, `scanner errors`) keep their conditions. Readers parsing the line by prefix (the bench, `docs`) tolerate the inserted segment. No other log line changes.
