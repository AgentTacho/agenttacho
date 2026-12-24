# Quickstart: Usage from Remote Sandboxes in One View

## Automated

```bash
make test
make test-release
```

Expected: the new suites `ProjectResolverForeignTests`, `ForeignProjectMatcherTests`, `OriginLabelTests` and `RemoteSandboxUsageTests` pass with the rest.

## By hand (real app, invented paths)

1. Create a harvested folder `~/agent-sessions/harvest/hostA/main/agents/claude/projects/p/` and copy a single Claude Code session file into it, then edit its `cwd` values to `/sandbox/<repo-folder-name>` for a repository you also work on locally. That repository needs a local session of its own in the read window, otherwise it is no match target (FR-005).
2. In Settings > Accounts, add `~/agent-sessions/harvest/*/*/agents/claude` to the Claude subscription's additional session directories.
3. Refresh. Open the account's per-project breakdown: the repository has one row, and its tokens include the copied session.
4. Settings > Log shows a `foreign working directories: N, matched M, own project K` line whose matched count includes the copied session's directory (other harvested sessions may add to the numbers), and the wildcard line ends with `origins: hostA/main`.
5. Remove the entry and delete the test folder.

See [contracts/project-matching.md](contracts/project-matching.md) for the rules being checked.
