import Foundation
import Testing
@testable import UsageCore

/// Spec 050 FR-010: which configuration changes can alter which usage
/// records count for a budget.
@Suite struct RecordSourcesTests {
    static func base() -> Configuration {
        var c = ConfigurationMergeTests.base()
        c.accounts.append(Account(id: "codex", displayName: "Codex", kind: .codexSubscription(CodexSubscriptionSettings())))
        c.accounts.append(Account(id: "plain", displayName: "Plain", kind: .subscription(SubscriptionSettings())))
        c.openCodeDirectories = ["~/lab"]
        return c
    }

    private func sources(_ change: (inout Configuration) -> Void = { _ in }) -> RecordSources {
        RecordSources(ConfigurationMergeTests.changed(Self.base(), change), paths: Paths(home: URL(fileURLWithPath: "/Users/tester")))
    }

    private static func token(_ config: inout Configuration, _ change: (inout TokenBasedSettings) -> Void) {
        var settings = config.accounts[1].kind.tokenBased!
        change(&settings)
        config.accounts[1].kind = .tokenBased(settings)
    }

    @Test func everyListedChangeDiffers() {
        let changes: [(String, (inout Configuration) -> Void)] = [
            ("account added", { $0.accounts.append(ArrangementReconcileTests.newSubscription("new")) }),
            ("account removed", { $0.accounts.remove(at: 2) }),
            ("type", { $0.accounts[0].kind = .codexSubscription(CodexSubscriptionSettings(codexHome: "~/.a")) }),
            ("harness", { Self.token(&$0) { $0.harness = .codex } }),
            ("Claude Code directory", { $0.accounts[0].kind = .subscription(SubscriptionSettings(credentialDirectory: "~/.b")) }),
            ("token-based directory", { Self.token(&$0) { $0.enteredSessionDirectory = "~/.b" } }),
            ("Codex home", { $0.accounts[3].kind = .codexSubscription(CodexSubscriptionSettings(codexHome: "~/.b")) }),
            ("additional directories", { $0.accounts[0].kind.additionalSessionDirectories = ["~/more"] }),
            ("session kind", { Self.token(&$0) { $0.sessionKind = .claudeCodeOtherProvider } }),
            ("condition", { Self.token(&$0) { $0.condition = MatchCondition(field: .model, operator: .contains, text: "glm") } }),
            ("custom marker", { $0.accounts[0].customMarker = "gw-" }),
            ("OpenCode directories", { $0.openCodeDirectories.append("~/more") }),
        ]
        for (name, change) in changes {
            #expect(sources(change) != sources(), "\(name)")
        }
    }

    /// Directories are compared as they take effect, and everything about
    /// display, notifications, limits, intervals and budgets is left out.
    @Test func otherChangesDoNotDiffer() {
        let changes: [(String, (inout Configuration) -> Void)] = [
            ("names and icons", {
                $0.accounts[0].displayName = "Renamed"
                $0.accounts[0].icon = "solid:robot"
                $0.groups[0].name = "Renamed"
            }),
            ("thresholds and visibility", {
                $0.accounts[4].kind = .subscription(SubscriptionSettings(shownInBar: false, thresholds: [50], headlineWindow: .claude(.fiveHour)))
            }),
            ("live limits", { $0.accounts[3].kind = .codexSubscription(CodexSubscriptionSettings(liveLimits: false)) }),
            ("intervals and switches", {
                $0.refreshIntervalSeconds = 900
                $0.adaptiveRefresh = false
                $0.notifySignInProblems = false
                $0.levelColor = .pill
                $0.weekFallback.hour = 9
            }),
            ("budgets", {
                $0.groups[0].budgetUSD = 99
                $0 = $0.movingAccountToOwnBudget(accountId: "m1")
            }),
            ("list order", { $0.accounts.reverse() }),
            ("an empty field and the default directory", {
                $0.accounts[4].kind = .subscription(SubscriptionSettings(credentialDirectory: " "))
                $0.accounts[3].kind = .codexSubscription(CodexSubscriptionSettings(codexHome: ""))
                Self.token(&$0) { $0.enteredSessionDirectory = "~/.claude/" }
            }),
            ("an absolute path and a blank entry", {
                $0.accounts[0].kind = .subscription(SubscriptionSettings(credentialDirectory: "/Users/tester/.a", thresholds: [80],
                                                                         additionalSessionDirectories: [" "]))
            }),
            ("a token-based account's marker", { $0.accounts[1].customMarker = "gw-" }),
            ("an empty marker", { $0.accounts[0].customMarker = "" }),
            ("an additional directory that is the account's own", {
                $0.accounts[0].kind.additionalSessionDirectories = ["~/.a/"]
                $0.accounts[3].kind.additionalSessionDirectories = ["~/.codex"]
            }),
            ("the OpenCode directory that is always read", { $0.openCodeDirectories.append("~/.local/share/opencode/") }),
        ]
        for (name, change) in changes {
            #expect(sources(change) == sources(), "\(name)")
        }
        let directoryOnly = sources { Self.token(&$0) { $0.sessionKind = .claudeCodeDirectoryOnly } }
        #expect(directoryOnly == sources {
            Self.token(&$0) {
                $0.sessionKind = .claudeCodeDirectoryOnly
                $0.condition = MatchCondition(field: .model, operator: .contains, text: "glm")
            }
        })
    }
}
