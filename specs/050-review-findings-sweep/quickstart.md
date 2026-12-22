# Quickstart: Checking the Feature

## Automated

```bash
make test
make test-release
make app
make app-demo
```

Expected: all pass. The suites to look at are `ConfigurationMergeTests`, `SettingsSessionTests`, `ConfigStoreTests`, `RecordSourcesTests`, `ThresholdTrackerTests`, `ResetTicketExpiryTrackerTests`, `CredentialAlertTrackerTests` and `RefreshCoordinatorTests`.

## By hand

Work on a copy: back up `~/.config/agenttacho/config.json` first. The log is in Settings > Log.

1. **Both edits survive.** Open Settings. Change `refreshIntervalSeconds` in the file with an editor, then change the level color in Settings. The file has both; the log says `configuration reloaded` and names no conflict.
2. **Conflict.** Change `levelColor` in the file, then set another color in Settings right away. Settings wins; the log names `levelColor`.
3. **Broken file.** Remove a brace from the file, then change something in Settings. "Not applied" shows the read error and the file is unchanged. Put the brace back and choose Refresh now: the change is applied and the line disappears.
4. **Broken at launch.** Quit, break the file, start AgentTacho with "start at login" on. The login item stays (System Settings > General > Login Items). Repair the file and refresh.
5. **Undo.** Change a setting in Settings, change another one in the file, then press Cmd-Z in Settings. Only the first is reverted.
6. **Wrong type.** Set `"showLevelSymbols": "yes"`. The configuration loads, the log names the key.

Restore the backup afterwards.
