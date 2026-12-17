<h1><img src="Resources/icons/macos/AgentTacho.png" alt="AgentTacho app icon" width="80" align="left">AgentTacho<br><sub><sup>Every agent, every plan, one menu bar</sup></sub></h1>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/glance-dark.webp">
  <img src="docs/images/glance-light.webp" alt="AgentTacho dropdown for a Claude Max account: plan windows and model limits with pace warnings, and usage per model" width="340" align="right">
</picture>

AgentTacho reads the usage your agents already record on this Mac and shows each account with an icon and usage in the menu bar. When a Claude or Codex window needs attention, the bar highlights it and counts down to a known reset at the limit. Click one for the detail: usage per model, project or tool, with a daily trend and a notification when you cross a threshold.

- **Claude Code on Pro or Max:** the real usage of every plan window Anthropic reports (today the 7-day window), plus model limits such as Fable's.
- **Codex on a ChatGPT plan:** every plan window with its reset time, live from ChatGPT, so usage on other machines counts too.
- **Pay-per-token accounts** (Vertex AI, OpenAI API): spend in US dollars against a weekly or monthly budget you set, priced from your agents' local logs.
- **Shared budgets:** several accounts under one budget, with a limit such as a company's monthly spending cap, or without one to just add up their spend.
- **Local first:** AgentTacho reads your agents' files on this Mac. Apart from the usage checks with Anthropic and ChatGPT, it makes no network calls on its own.

It works with Claude Code, Codex and OpenCode, on macOS 14 or newer with Apple Silicon. For the markers, the pace bars, the Settings tabs and everything else, see the [documentation](docs/README.md).

See it in action with screenshots at **[agenttacho.dev](https://agenttacho.dev)**.

## Status

A personal project, built for my own setup and shared as is. It runs on macOS 14 or newer with Apple Silicon and reads usage from three agent harnesses: Claude Code, Codex and OpenCode.

AgentTacho is not affiliated with Anthropic, OpenAI, Google or the OpenCode project. The subscription percentages come from an undocumented Anthropic endpoint that Claude Code itself uses (`/api/oauth/usage`). It can change or disappear without notice, and then the subscription rows show an error while token-based accounts keep working. The same goes for the ChatGPT usage service behind the Codex plan limits (`/backend-api/wham/usage`); when it changes, Codex subscription accounts fall back to the limits recorded in the local Codex sessions.

## Install

AgentTacho needs macOS 14 or newer on Apple Silicon.

```bash
brew install --cask agenttacho/tap/agenttacho
```

Or download `AgentTacho-X.Y.Z.dmg` from the [latest release](https://github.com/AgentTacho/agenttacho/releases/latest), open it and drag AgentTacho onto the Applications folder. The app updates itself from GitHub; the full detail, including Homebrew and the updater, is in [docs/installation.md](docs/installation.md).

## Build

Requirements: macOS 14 or newer on Apple Silicon, and the Xcode Command Line Tools with Swift 5.10 or newer. There are no third-party Swift packages.

```bash
make test     # unit tests for the UsageCore library
make app      # builds build/AgentTacho.app
make run      # builds and opens the app
```

Build only through the Makefile, never `swift build` or `xcodebuild` directly. The demo build, the project layout and the scripts are in [docs/development.md](docs/development.md).

## How it works

- **Claude Code.** AgentTacho reads Claude Code's session files in the `projects` folder of each account's Claude Code directory, set in Settings > Accounts: the directory of every Claude subscription and token-based Claude Code account. An account whose field is empty uses `~/.claude`, so `~/.claude/projects` is read only when an account resolves to it, and without a Claude account no Claude Code session is read. From a token-based account's directory it reads session files only, never a login. A directory named by more than one account is read once. After the first scan it only rereads files that changed. Several Claude Code profiles may link their `projects` folders to one shared folder, so the folder a file was found in does not say which profile wrote it. Since Claude Code 2.1.300 a session file also holds request shape lines (`api-request-shape`), whose system prompt names the profile's memory folder, `<configuration directory>/projects/<project>/memory/`. AgentTacho searches these lines for the Claude Code directories of your accounts, takes only the directory it finds, keeps nothing else of them, and still only reads. A session that names an account's directory counts for that account. Without that information (older sessions, or auto-memory off) the token-based account's session kind decides: Vertex counts request ids starting with `req_vrtx_`, Other provider counts records without an Anthropic `req_` id, such as a company gateway's, and Directory only counts nothing beyond the directory; other `req_` ids are direct Anthropic sessions of a Claude subscription. An optional condition narrows a kind (a model, request id or message id that starts with or contains a text or matches a regular expression, ignoring case) and never makes a record of another kind count. Each Claude account can also list additional session directories, whose `projects` folders count for its usage as well: session files only, never a login, and the plan limits still come from the account's own directory. An entry may use `*` for any folder name at one level, such as `~/agent-sessions/openshell/*/claude`; the matching folders are looked up again at every refresh. AgentTacho runs no tool and pulls nothing out of sandboxes: it reads only what other tools have copied to folders on this Mac.
- **Claude Code Auto mode.** In Auto mode, Claude Code asks a classifier model before each tool call. These calls are billed like any other request, but they appear neither in the session file nor in Claude Code's usage events. With the environment variable `AUTOMODE_DECISION_LOG=1`, Claude Code writes every decision to `.automode_decisions.jsonl` in the session's working directory. When that file exists in the working directory of a Claude Code session AgentTacho counts, AgentTacho reads it too and adds each classifier call's tokens to the session's model row and project. A call counts for the account of the session that ran in that directory at that time (up to 5 minutes after its last record); when sessions of different accounts overlap there, it stays Unassigned. AgentTacho never turns the log on: use aprofile's `features` command, or add `"AUTOMODE_DECISION_LOG": "1"` to the `env` block of the profile's `settings.json`. The log is an undocumented Claude Code diagnostic that may change or disappear with any Claude Code version; rows AgentTacho cannot read are skipped and counted in the diagnostic log. Since every working directory gets its own log file, add `.automode_decisions.jsonl` to your global gitignore (the file `git config --global core.excludesFile` names).
- **Codex.** AgentTacho reads the rollout files in the `sessions` folder of each account's Codex home: the home of every Codex subscription and token-based Codex account. An account whose field is empty uses `~/.codex`, and without a Codex account no Codex session is read. From a token-based account's home it reads session files only, never `auth.json`. Usage is the change of each session's running token total, so repeated events never count twice. A session whose rate-limit snapshot names a ChatGPT plan counts for the Codex subscription account (a subagent follows its parent session); every other session is API-key usage and counts for the token-based Codex account, which counts API-key sessions and can narrow them with a condition. The same rate-limit snapshots supply the fallback for the plan limits, taken only from the account's own Codex home. Codex accounts can list additional session directories too: their `sessions` folders count for the account, with `*` for one folder level as for Claude Code, and nothing else in them is read, neither `auth.json` nor plan limits.
- **Codex plan limits.** With live limits on (the default), AgentTacho reads the access token from `auth.json` in the account's Codex home at each refresh and asks the ChatGPT usage service for the plan's current limits, as Codex itself does. It never refreshes that sign-in: only Codex renews it while it runs. If the token has expired, or the service has already rejected it (a manual refresh tries a rejected token once more), AgentTacho makes no request and shows the newest snapshot, with a note to run Codex. Redirects are refused, so the token only ever goes to that one address. With live limits off, AgentTacho neither reads the sign-in nor contacts the service, and shows only the newest snapshot.
- **OpenCode.** AgentTacho reads `~/.local/share/opencode/opencode.db` (and any extra data directories, where `*` stands for one folder level and each matching folder with an `opencode.db` counts) read-only. Code stored in the database file cannot call functions that are unsafe for untrusted files (SQLite's `trusted_schema=OFF`), virtual table modules are switched off, and each database is read in its own layout, detected per file: the v1 tables `message` and `session`, or the 2.x tables `session_v2` and `session_message`, must be ordinary tables, not views or virtual tables, and a database holding both layouts' tables reads as v1. OpenCode 2.5.1 migrates a database in place by importing its history into the 2.x tables while keeping the v1 tables, so a database migrated in place keeps reading as v1 and messages written to the 2.x tables after the migration are not counted; a database without the v1 tables, as a fresh OpenCode 2.x installation creates, reads the 2.x layout. After the first read, only messages that changed are read. A database that does not pass these checks is treated like an unreadable one. Each completed assistant message counts once. Its provider decides among the token-based OpenCode accounts: `google-vertex` and `google-vertex-anthropic` count for kind Vertex, `openai` for kind OpenAI, any other provider for kind Other provider with a condition that says which; a message without a provider stays Unassigned. An account reads one harness only, so OpenCode usage needs its own OpenCode account; a budget group puts it under one budget with a Claude Code account. OpenCode's own cost estimate is ignored. If the database is busy, the previous OpenCode values stay, marked stale.
- **Breakdowns.** Every account, group and Unassigned entry can show its usage per model, per project or per harness.
- **Prices.** The built-in table is in `Sources/UsageCore/Resources/prices.json`, and imported prices and your overrides are layered on top of it (see [docs/prices.md](docs/prices.md)). A model without a price is counted as unpriced, and the total of its budget (a group or an own budget) is marked incomplete until you add a price.
- **Subscription limits.** At each refresh, AgentTacho reads Claude Code's stored login from the macOS keychain through Apple's `/usr/bin/security` tool, and asks Anthropic's usage endpoint for the current utilization. Claude Code's keychain items already trust that tool, so no keychain dialog appears.

## Security and privacy

To show your plan limits, AgentTacho reads the sign-in tokens of Claude Code and Codex and uses them to ask Anthropic and OpenAI for your usage. That makes it a program with access to secrets, so this section spells out what it reads, what for, and what that means for you.

### What it reads, and why

| What | Where | What for | What it keeps |
|---|---|---|---|
| Claude Code login | The macOS keychain item `Claude Code-credentials` (one per Claude Code directory), read with Apple's `/usr/bin/security` tool | Asking Anthropic for your plan windows, model limits and free limit resets | The access token and its expiry, in memory for one request. The item also holds Claude Code's refresh token, which AgentTacho discards. |
| Codex sign-in | `auth.json` in the Codex home, only for Codex subscription accounts with live limits on | Asking ChatGPT for your plan limits and your free limit resets | The access token and account ID, in memory for one request. The refresh token and ID token are never decoded. |
| Agent session data | The `projects` folder of each Claude subscription or token-based Claude Code account's Claude Code directory and the `sessions` folder of each Codex subscription or token-based Codex account's Codex home, `~/.claude` or `~/.codex` for an empty field and nothing for an agent without an account (for a token-based account, session files only: never a login or `auth.json`), and of each account's additional session directories (session files only, read-only, wildcard matches looked up again at every refresh), OpenCode's `opencode.db` of the default and each extra or matched data directory (read-only, without functions that are unsafe for untrusted files, and only from the ordinary tables of its own layout, the v1 tables `message` and `session` or the 2.x tables `session_v2` and `session_message`). In Claude Code session files, the request shape lines are searched for your accounts' Claude Code directories, without decoding them | Counting tokens per model, project and day, and telling apart Claude Code profiles that share one `projects` folder | Token counts, model and project names, and the configured Claude Code directory a session ran under. Nothing else of a request shape line (system prompt, instructions or file contents) is kept, logged or shown. OpenCode's credential files are never opened. |
| Claude Code's Auto-mode decision log | `.automode_decisions.jsonl` in the working directory of each Claude Code session AgentTacho counts, when the file exists (read-only, regular files only, at most 64 MB, a check that hangs is given up after 2 seconds) | Counting the tokens of Auto mode's classifier calls, which the session files miss | When a session's working directory holds this log, AgentTacho reads it there too, keeping only timestamps, model names and token counts. Tool names, decisions and reasons are never kept, logged or shown. |
| System state (with Adapt refresh on) | Seconds since the last keyboard or mouse input, screen lock and display sleep, Low Power Mode and thermal state, from macOS without any permission | Slowing the refresh while you are away or the Mac saves power | Only whether you are idle, in Low Power Mode or under thermal pressure. No keystrokes or input events are read. |
| Homebrew's record of the `agenttacho` cask | The links in `/opt/homebrew/Caskroom/agenttacho` and `/usr/local/Caskroom/agenttacho` | Telling a Homebrew install apart, so updates go through Homebrew | Whether the cask's link points at the running app |

### Where the tokens go

- The Claude access token goes only to `https://api.anthropic.com/api/oauth/usage`, with the query flag `cedar_ember=1` that asks for your free limit resets in the same answer. That request carries Claude Code's own User-Agent (`claude-cli/<version> (external, cli)`), because the usage service includes the free limit resets only in answers to the CLI itself; without that header the answer still has the plan windows, just no resets. The Codex token and account ID go only to `https://chatgpt.com/backend-api/wham/usage` and, after a successful answer there, to `https://chatgpt.com/backend-api/wham/rate-limit-reset-credits`, which lists your free limit resets. All these requests are read-only, refuse redirects, keep no cache or cookies, and give up after 45 seconds in total (the free limit reset list after 10 seconds), so a slow server cannot keep a token in an open request.
- With live limits turned off, AgentTacho neither reads the Codex sign-in nor contacts ChatGPT.
- Tokens are never written to the configuration, the log, notifications or any other file. AgentTacho never refreshes or changes a login and never writes to your agents' files.
- Apart from the update check, no other server receives anything, and there is no telemetry. Besides the update check, AgentTacho downloads only two things, both without credentials and only when you ask: the update's disk image from GitHub, after you click Install (see [installation](docs/installation.md#what-the-update-check-sends-and-verifies) for what the update check sends and verifies), and LiteLLM's price list from `raw.githubusercontent.com`, when you choose it from the Import menu.

### What it writes

AgentTacho writes only its own files: the configuration in `~/.config/agenttacho/`, the diagnostic log in `~/Library/Logs/agenttacho/`, `~/Library/Application Support/agenttacho/last-good.json`, its UI preferences (such as the last Settings tab) and the record of free limit reset reminders already sent (account ID, expiry time and step, under `freeResetNotices`) in the macOS defaults, and a price CSV export where you choose to save it. `last-good.json` holds, per subscription account, the last plan-limit percentages and reset times, the names of model-specific limits, the Claude window kinds and groups as Anthropic reports them with the identities, names and lengths AgentTacho derives from them, the Codex window lengths and limit-reached flags, the time they were fetched, the Claude Code directory or Codex home they came from, and the Codex plan type. It never holds a token, a ChatGPT account ID, an email address or your free limit resets, which AgentTacho keeps in memory only; accounts are keyed by the IDs from your AgentTacho configuration. It is readable only by you (mode 0600, in a 0700 directory) and is replaced as a whole on every write. Deleting it is safe: AgentTacho writes a new one after the next successful refresh.

### What you should know

- **No keychain dialog does not mean special trust.** Claude Code's keychain item lets `/usr/bin/security` read it without asking, so any program running under your account can read that token the same way. AgentTacho does not weaken this protection, and it does not add any either.
- **The tokens are powerful.** Claude Code's access token can do what Claude Code can do with your subscription, and the Codex token can act on your ChatGPT account. AgentTacho uses each one for at most one read-only request per account and refresh (two for Codex: the plan limits, then the list of free limit resets), at the refresh interval (every 5 minutes by default). With Adapt refresh on, these requests come less often while no agent is active, you are away or the Mac saves power, but at least every 30 minutes (or at the refresh interval, if that is longer); opening the menu or coming back to the Mac adds a refresh, at most one request per minute. On top of that come at most one extra request 30 seconds after a refresh that could not reach the service or got a server error (HTTP 5xx), one retry when a rate limit ends, and, each time you click "Refresh now" within a minute of a request that could not reach the service, one request for each account that got no answer (a rate-limit wait still holds these back). If Anthropic refuses the free limit reset flag, AgentTacho repeats that request once without it and stops sending the flag until the next launch. AgentTacho only reads free limit resets; it never redeems one.
- **AgentTacho is not sandboxed.** The macOS App Sandbox would block reading other apps' files and keychain items, which is the whole job. It runs with your user account's access, so what it reads is limited by its code, not by macOS.
- **The usage endpoints are undocumented.** Claude Code and Codex call them themselves, and AgentTacho sends the same kind of request. Neither Anthropic nor OpenAI documents or endorses this use, and either can change it at any time.
- **A failing sign-in is notified once.** When a sign-in that worked is rejected or removed, or has been expired for a day, AgentTacho sends one notification naming the account and the command to run, never a token, and removes it once the sign-in works again. "Notify when a sign-in stops working" in Settings > General > Notifications turns this off.
- **An expiring free limit reset is reminded twice.** When a free limit reset of an account expires within 3 days, and again within 24 hours, AgentTacho sends one notification naming the account, the number of resets and the expiry time, never a token or an identifier from the service. "Notify before a free limit reset expires" in Settings > General > Notifications turns this off.
- **Usage data is stored in plain text.** The configuration, the saved limits in `last-good.json` and the diagnostic log at `~/Library/Logs/agenttacho/usage.log` (at most 5 MB together with its one older file `usage.log.1`, a few lines per refresh) contain account names, project names, plan limits and spend, but no credentials. The log also notes when you went idle or came back and when Low Power Mode or thermal pressure changed. Any program running as you can read them. Settings > Log shows the newest lines.
- **You trust the build.** Releases are signed with a Developer ID certificate and notarized by Apple. That proves who signed the app and that Apple's malware scan passed, not that the binary matches this source code. Releases are built on the maintainer's Mac and are not reproducible yet. To be sure, read the code and build it yourself with `make app`.

## Documentation

The full reference lives in [`docs/`](docs/README.md): [installation](docs/installation.md), [reading the bar](docs/usage.md), [accounts and budgets](docs/accounts-and-budgets.md), [configuration](docs/configuration.md), [prices](docs/prices.md) and [build and development](docs/development.md). It is interim material that a proper reference on [agenttacho.dev](https://agenttacho.dev) will supersede.

## Contributing

Contributions are welcome, AI-assisted ones included: open an issue first, and start the pull request once it is accepted. Spec-driven development with [Spec Kit](https://github.com/github/spec-kit) and [cc-spex](https://github.com/rhuss/cc-spex) is recommended but not required. See [CONTRIBUTING.md](CONTRIBUTING.md) for the details, and [AGENTS.md](AGENTS.md) and the [constitution](.specify/memory/constitution.md) for the conventions.

Maintainers: the release procedure is in [HOWTO_RELEASE.md](HOWTO_RELEASE.md), and the website guide in [docs/website.md](docs/website.md).

## Credits

The icons are [Font Awesome Free](https://fontawesome.com) 7.3.1 by Fonticons, Inc. The icons are licensed under CC BY 4.0, the fonts under SIL OFL 1.1, and the code under MIT. See `Sources/UsageCore/Resources/FontAwesome/LICENSE.txt`.

## License

Apache License 2.0, see [LICENSE](LICENSE). The bundled Font Awesome files keep their own licenses, listed above.

---

Author: Roland Huß [AIA PAI Nc Hin R Claude Opus 5.5 v1.0](https://aiattribution.github.io/statements/AIA-PAI-Nc-Hin-R-?model=Claude%20Opus%205.5-v1.0)
