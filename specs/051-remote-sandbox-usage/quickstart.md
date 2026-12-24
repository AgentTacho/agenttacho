# Quickstart: Usage from Remote Sandboxes in One View

## Automated

```bash
make test
make test-release
```

Expected: the new suites `ProjectResolverForeignTests`, `ForeignProjectMatcherTests`, `OriginLabelTests` and `RemoteSandboxUsageTests` pass with the rest.

## By hand (real app, invented paths)

1. Create a harvested folder by copying one of your Claude Code `projects` trees into `~/agent-sessions/harvest/hostA/main/agents/claude/projects/`, then edit one session's `cwd` values to `/sandbox/<repo-folder-name>` for a repository you also work on locally.
2. In Settings > Accounts, add `~/agent-sessions/harvest/*/*/agents/claude` to the Claude subscription's additional session directories.
3. Refresh. Open the account's per-project breakdown: the repository has one row, and its tokens include the copied session.
4. Settings > Log shows `foreign working directories: 1, matched 1, own project 0` and the wildcard line ends with `origins: hostA/main`.
5. Remove the entry and delete the test folder.

See [contracts/project-matching.md](contracts/project-matching.md) for the rules being checked.
