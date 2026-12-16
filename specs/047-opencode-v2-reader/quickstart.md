# Validate the OpenCode 2.x reader

1. Run `make test` and `make test-release` from the app worktree. The OpenCode source tests cover the equivalence of v1 and 2.x fixtures, mixed-layout refreshes, empty databases, incomplete messages, deleted messages, layout changes and hardened-open refusals.
2. On a machine with real OpenCode 2.x profiles, add `~/.local/share/aprofile/profiles/opencode/*/data/opencode` on Settings > Sources (or point a build at an invented copy of that shape). The refresh log names each profile database; the dropdown's OpenCode account shows the summed, priced usage of all of them.
3. Keep a v1-layout `opencode.db` in another configured directory. One refresh reads both layouts; neither reports a layout error.
4. Watch a streaming message: while OpenCode writes it, the usage does not include it; after it completes, the next refresh counts it exactly once even though the database file may not have changed size or date (FR-004).
5. Check the README "How it works" OpenCode bullet names both layouts' ordinary tables.
