import AppKit
import ServiceManagement
import SwiftUI
import UsageCore
#if AGENTTACHO_DEMO
import DemoMode
#endif

@main
struct AgentTachoApp: App {
    @State private var model: AppModel

    init() {
        // AgentTacho runs only once; the check must come before the model,
        // which starts refreshing as soon as it exists.
        SingleInstance.ensure()
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        MenuBarExtra {
            DropdownView(model: model)
        } label: {
            BarLabelView(items: model.barItems, display: model.configuration.levelDisplay)
        }
        .menuBarExtraStyle(.window)

        // The standard settings window: toolbar panes, title per pane, no
        // minimize or zoom (Apple HIG, Settings).
        Settings {
            SettingsView(model: model)
        }
    }
}

/// Owns the configuration store, the refresh coordinator, the refresh timer
/// and the wake observer. Everything the views need comes from here.
@MainActor
@Observable
final class AppModel {

    let paths: Paths
    let configStore: ConfigStore
    let log: DiagnosticLog
    let coordinator: RefreshCoordinator
    let credentialReader: any CredentialReader
    let builtInPrices: PriceTable
    /// Owns `imported-prices.json` (FR-025 to FR-027).
    let importedPriceStore: ImportedPriceStore
    /// The update check and install (spec 013).
    let updater: Updater

    private(set) var snapshot: UsageSnapshot?
    /// Spec 046 FR-008: shared display time for the bar and subscription sections.
    private(set) var subscriptionPresentationTime: Date?
    /// The dropdown's pace line, nil while every pace is at the base or
    /// adaptive refresh is off (spec 016 FR-016).
    private(set) var paceStatus: RefreshPaceStatus?
    /// The configuration the app runs on, and whether it only stands in for
    /// a broken file; always taken over together (spec 050 research R5).
    private(set) var configurationState: ConfigStore.State
    var configuration: Configuration { configurationState.configuration }
    /// Counts the published refresh results, so the Settings window can try
    /// a refused change again after each (spec 050 FR-006, research R6).
    private(set) var refreshResults = 0
    /// The stored imports, updated after every apply or removal.
    private(set) var importedPrices: ImportedPrices
    /// Set when the stored imports could not be read at launch (FR-027);
    /// cleared by the next successful apply or removal.
    private(set) var importedPricesNotice: String?

    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var consumerTask: Task<Void, Never>?
    @ObservationIgnored private var currentInterval: Int = Configuration.defaultRefreshIntervalSeconds
    /// Whether the running timer is the adaptive one (spec 016 FR-001).
    @ObservationIgnored private var currentAdaptive = true
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private var clockObserver: NSObjectProtocol?
    @ObservationIgnored private var conditionsMonitor: SystemConditionsMonitor?
    @ObservationIgnored private var thresholdTracker = ThresholdTracker()
    /// Credential notifications (spec 014): baseline per account, one
    /// notification per failure episode.
    @ObservationIgnored private var credentialTracker: CredentialAlertTracker
    /// Free limit reset reminders (spec 033 FR-014, FR-016): two steps per
    /// account and expiry time, recorded in the macOS defaults so a
    /// relaunch does not repeat them.
    @ObservationIgnored private var resetTicketTracker: ResetTicketExpiryTracker
    /// True once a snapshot from a refresh (not the early result from saved
    /// values) arrived (spec 010 FR-015).
    @ObservationIgnored private var sawRefreshResult = false
    /// Whether the login item was brought in line with the configuration
    /// (spec 050 FR-007).
    @ObservationIgnored private var loginItem = LoginItemReconciliation()
    /// Created in `init`, not on first use, so the notification click
    /// handler exists before any click (spec 014 FR-013).
    @ObservationIgnored private let notifications: NotificationPresenter

    #if AGENTTACHO_DEMO
    /// The demo build's own folders, apart from AgentTacho's (spec 024 FR-005).
    nonisolated static let dataPaths = Paths(appFolder: "agenttacho-demo")
    /// Why the scenario could not be played; shown in the dropdown's error
    /// area (spec 024 FR-013).
    private(set) var demoScenarioError: String?
    @ObservationIgnored private var demo: DemoRun?
    #else
    nonisolated static let dataPaths = Paths()
    #endif

    init(paths: Paths = AppModel.dataPaths) {
        self.paths = paths
        let log = DiagnosticLog(fileURL: paths.logFileURL)
        // Icon labels need the bundled Font Awesome fonts before the first draw.
        IconFont.register(log: log)
        #if AGENTTACHO_DEMO
        // The scenario's configuration and prices are written before the
        // stores read them (spec 024 FR-009); no credential is ever read
        // (FR-006).
        let demoRun = DemoRun.start(paths: paths, log: log)
        let reader = NoCredentials()
        let store = ConfigStore(fileURL: paths.configFileURL, makeDefault: { Configuration() })
        #else
        // Reads through /usr/bin/security, which Claude Code's keychain items
        // trust, so no keychain dialog appears after a rebuild.
        let reader = SecurityToolCredentialReader(paths: paths)
        let store = ConfigStore(fileURL: paths.configFileURL, makeDefault: {
            // FR-034: first launch without a file gets a subscription account
            // when the default keychain item exists. The same default stands
            // in for a file that is broken at launch, without being written
            // (spec 050 FR-006, FR-007).
            let hasCredentials = reader.hasDefaultCredential()
            log.append(source: "config", message: "no configuration file that can be read, using the default (credentials found: \(hasCredentials))")
            return ConfigStore.makeDefault(hasDefaultCredentials: hasCredentials)
        })
        #endif
        self.log = log
        self.configStore = store
        self.credentialReader = reader
        self.builtInPrices = (try? PriceTable.builtIn()) ?? PriceTable(entries: [])
        let priceStore = ImportedPriceStore(fileURL: paths.importedPricesFileURL)
        self.importedPrices = priceStore.load()
        self.importedPricesNotice = priceStore.loadError
        if let reason = priceStore.loadError {
            log.append(source: "prices", message: "imported prices ignored, using manual and built-in prices: \(reason)")
        }
        self.importedPriceStore = priceStore
        self.coordinator = RefreshCoordinator(configStore: store, log: log, resolver: WindowResolver(), aggregator: Aggregator())
        self.configurationState = store.state
        self.credentialTracker = CredentialAlertTracker(paths: paths)
        self.resetTicketTracker = ResetTicketExpiryTracker(store: UserDefaultsResetTicketNoticeStore(defaults: .standard))
        self.updater = Updater(log: log)
        log.append(source: "app", message: "launch, \(AppVersionInfo(infoDictionary: Bundle.main.infoDictionary ?? [:]).label)")
        // The direction of the configuration in effect when a notification
        // is posted (spec 030 FR-016).
        self.notifications = NotificationPresenter(log: log, direction: { store.current.displayDirection },
                                                   notifyFreeResetExpiry: { store.current.notifyFreeResetExpiry })

        // A reminder counts as delivered once the system accepted it (spec
        // 050 FR-014).
        notifications.onReminderOutcome = { [weak self] alert, outcome in
            self?.resetTicketTracker.record(outcome, for: alert)
        }

        startConsumingSnapshots()
        observeWake()
        observeClockChange()
        restartTimer(interval: configStore.current.refreshIntervalSeconds, adaptive: configStore.current.adaptiveRefresh)
        // Launch cleanup only: the configuration file is not loaded yet
        // (`store.current` is still the default), so the schedule starts
        // when the first snapshot applies the loaded `checksForUpdates`. The
        // first automatic check stays 5 minutes after launch (spec 013
        // FR-001, FR-002, SC-005).
        updater.start()

        #if AGENTTACHO_DEMO
        // The three demo sources replace the five real ones; nothing is
        // saved or restored (spec 024 FR-006, FR-009). Without a scenario no
        // source runs and the dropdown shows the problem (FR-013).
        self.demo = demoRun
        self.demoScenarioError = demoRun.error
        let coordinator = self.coordinator
        let sources = demoRun.player.map {
            DemoSetup.sources(player: $0, builtInPrices: builtInPrices, importedPrices: { priceStore.current })
        } ?? []
        Task {
            for source in sources {
                await coordinator.register(source)
            }
            await coordinator.requestRefresh(trigger: .launch)
        }
        demoRun.scheduleFrames(coordinator: coordinator)
        #else
        // The last good values of the previous launch, AgentTacho's own file
        // (spec 010 FR-013 to FR-018). Logged without any values.
        let (savedValues, savedProblem) = LastGoodStore.load(from: paths.lastGoodFileURL)
        if let savedProblem {
            log.append(source: "lastGood", message: savedProblem)
        } else if let savedValues {
            log.append(source: "lastGood", message: "loaded saved last good values: \(savedValues.claude.count) Claude, \(savedValues.codex.count) Codex account(s)")
        }
        let lastGoodStore = LastGoodStore(fileURL: paths.lastGoodFileURL, initial: savedValues, log: log)

        // Register sources, then run the first refresh immediately (FR-024).
        let subscriptionSource = SubscriptionSource(credentialReader: reader, client: UsageEndpointClient(), log: log,
                                                    store: lastGoodStore, paths: paths)
        let sessionLogSource: SessionLogSource?
        do {
            sessionLogSource = try SessionLogSource(paths: paths, log: log, builtInPrices: builtInPrices, importedPrices: priceStore)
        } catch {
            sessionLogSource = nil
            log.append(source: SessionLogSource.sourceName, message: "disabled: \(error)")
        }
        // OpenCode's database, read-only (spec 006 FR-001).
        let openCodeSource: OpenCodeSource?
        do {
            openCodeSource = try OpenCodeSource(paths: paths, log: log, builtInPrices: builtInPrices, importedPrices: priceStore)
        } catch {
            openCodeSource = nil
            log.append(source: OpenCodeSource.sourceName, message: "disabled: \(error)")
        }
        // Codex rollout files, read-only; the auth mode comes from the logs
        // only, never from credential files (spec 006 FR-001, FR-014).
        let codexSource: CodexSessionSource?
        do {
            codexSource = try CodexSessionSource(paths: paths, log: log, builtInPrices: builtInPrices, importedPrices: priceStore)
        } catch {
            codexSource = nil
            log.append(source: CodexSessionSource.sourceName, message: "disabled: \(error)")
        }
        // Codex plan limits: live from the ChatGPT usage service with the
        // sign-in in each account's Codex home (read, never renewed), local
        // snapshots as the fallback (spec 007 FR-002 to FR-005).
        let codexLimitsSource = CodexLimitsSource(credentialReader: FileCodexCredentialReader(paths: paths),
                                                  client: CodexUsageClient(), log: log, paths: paths, store: lastGoodStore)
        let coordinator = self.coordinator
        Task {
            await coordinator.register(subscriptionSource)
            if let sessionLogSource {
                await coordinator.register(sessionLogSource)
            }
            if let openCodeSource {
                await coordinator.register(openCodeSource)
            }
            if let codexSource {
                await coordinator.register(codexSource)
            }
            await coordinator.register(codexLimitsSource)
            // Saved values right away, before the first refresh (spec 010 FR-015).
            await coordinator.publishSavedValues()
            await coordinator.requestRefresh(trigger: .launch)
        }
        #endif
    }

    var barItems: [BarItem] {
        BarLayout.segments(snapshot: snapshot, configuration: configuration, now: subscriptionPresentationTime)
    }

    /// Re-arm only while there is a visible countdown (spec 046 FR-008).
    /// The task redraws and resolves the cached windows without a refresh.
    /// Every redraw presents at the wall clock, never ahead of it, and the
    /// next tick counts from there, so after a wake, a clock change or a
    /// sleep that ends early or late by the wall clock the countdown shows
    /// the time really left.
    private func updateCountdownPresentation() {
        countdownTask?.cancel()
        countdownTask = nil
        guard snapshot != nil else { return }
        let now = Date.now
        subscriptionPresentationTime = now
        guard let next = BarLayout.nextCountdownUpdate(items: barItems, now: now) else { return }
        countdownTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(BarLayout.countdownDelay(until: next, now: .now)))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.updateCountdownPresentation()
        }
    }

    // MARK: Actions

    /// "Refresh now": calls the usage endpoints unless the last fetch is
    /// under 60 s old or a rate-limit block is active. Within the 60 s, an
    /// account or Codex home whose last request got no answer is asked
    /// again; the decision is made in `UsageCore` (spec 021 FR-003, FR-009).
    func refreshNow() {
        let coordinator = self.coordinator
        Task { await coordinator.requestRefresh(trigger: .manual) }
    }

    /// Opening the dropdown refreshes when a usage endpoint's last call is
    /// at least a minute old; never with adaptive refresh off (spec 016
    /// FR-002, FR-012).
    func dropdownOpened() {
        guard configuration.adaptiveRefresh else { return }
        let coordinator = self.coordinator
        Task { await coordinator.refreshOnOpenIfDue() }
    }

    func openLog() {
        if !FileManager.default.fileExists(atPath: paths.logFileURL.path) {
            log.append(source: "app", message: "log opened")
        }
        NSWorkspace.shared.open(paths.logFileURL)
    }

    /// Applies a change from the settings window, which applies changes as
    /// they are made, on top of the configuration in the file (spec 050
    /// FR-001); throws when the file is broken or the result is not valid,
    /// and then nothing is written. Only changes that affect what a
    /// refresh computes trigger one; icon, name, visibility and
    /// threshold edits just redraw from the existing snapshot. Only
    /// subscription changes may call the usage endpoint; all other
    /// data-relevant edits re-price locally. A hand edit this read found is
    /// taken over with its effects, also when nothing had to be written.
    func saveConfiguration(_ change: SettingsChange) throws -> SettingsResult {
        let previous = configuration
        let applied = Result { try configStore.applySettings(change) }
        logLoadNotes()
        let result = try applied.get()
        let config = result.configuration
        configurationState = configStore.state
        updateCountdownPresentation()
        let refresh = config.needsRefresh(comparedTo: previous)
        let trigger: RefreshTrigger = config.needsNetworkRefresh(comparedTo: previous) ? .settings : .local
        if let line = ConfigurationLogText.notReverted(result.notReverted) {
            log.append(source: "config", message: line)
        }
        if result.written {
            if let line = ConfigurationLogText.conflicts(result.conflicts) {
                log.append(source: "config", message: line)
            }
            log.append(source: "config", message: ConfigurationLogText.saved(config, refresh: refresh ? trigger : nil))
        }
        // The interval or the toggle causes no refresh; the timer is
        // re-armed instead (spec 016 research R10).
        if config.refreshIntervalSeconds != currentInterval || config.adaptiveRefresh != currentAdaptive {
            restartTimer(interval: config.refreshIntervalSeconds, adaptive: config.adaptiveRefresh)
        }
        applyStartAtLogin(config.startAtLogin)
        // The credential notification switch takes effect without a refresh
        // (spec 014 FR-012, research R5). The demo build sends none (spec
        // 024 FR-008).
        #if !AGENTTACHO_DEMO
        let credentialEvents = credentialTracker.configurationChanged(config)
        logNotificationNotes(credentialTracker.takeNotes())
        if !credentialEvents.isEmpty {
            notifications.handle(credentialEvents)
        }
        // A changed login ignores the tickets of refreshes already running
        // (spec 033 FR-014); the switch turned off settles the reminders
        // that wait for permission (spec 050 FR-014).
        let expiryEvents = resetTicketTracker.configurationChanged(config)
        if !expiryEvents.isEmpty {
            notifications.handle(expiryEvents)
        }
        #endif
        updater.apply(automatic: config.checksForUpdates)
        if refresh {
            let coordinator = self.coordinator
            Task { await coordinator.requestRefresh(trigger: trigger) }
        }
        return result
    }

    /// The notes of a file read by a save or a headline click go to the log
    /// at once, before the line of the save itself; a refresh logs those of
    /// its own read (spec 050 FR-008, FR-017).
    private func logLoadNotes() {
        for note in configStore.takeLoadNotes() {
            log.append(source: "config", message: note)
        }
    }

    /// Stores the headline window a click on a window row chose (spec 027
    /// FR-001, FR-011, research R6): saves the configuration and redraws
    /// from the current snapshot, without restarting the refresh timer or
    /// sending a notification. A click on the preferred row changes nothing
    /// unless it clears an unavailable choice. The
    /// choice is applied to the file on disk, so a hand edit made since the
    /// last refresh is kept; the in-memory configuration takes only the
    /// choice, and the hand edit is picked up by the next refresh with its
    /// side effects, as before. When the file is broken or the save fails,
    /// the configuration stays as it was.
    func setHeadline(accountId: String, choice: HeadlineChoice?) {
        let shown = configuration.settingHeadline(choice, accountId: accountId)
        do {
            let update = Result { try configStore.update { $0.settingHeadline(choice, accountId: accountId) } }
            logLoadNotes()
            let written = try update.get()
            if shown != configuration {
                // The placeholder flag stays with the configuration shown
                // here; the next refresh brings both (spec 050 research R5).
                configurationState.configuration = shown
                updateCountdownPresentation()
            }
            guard written != nil else { return }
            let kind = shown.account(id: accountId)?.kind
            let stored = kind?.subscription?.headlineWindow ?? kind?.codexSubscription?.headlineWindow
            log.append(source: "config", message: "headline window of \(accountId): \(Configuration.clipped(stored?.stored ?? "default"))")
        } catch {
            log.append(source: "config", message: "headline window of \(accountId) not saved: \(error)")
        }
    }

    // MARK: Prices

    /// The layered price table with the given manual overrides (FR-001).
    func effectivePrices(overrides: [PriceEntry]) -> PriceTable {
        PriceTable.effective(builtIn: builtInPrices, imported: importedPrices, overrides: overrides)
    }

    /// Canonical ids of the models in every breakdown of the current
    /// snapshot (`UsageSnapshot.usedModels`); nil before the first snapshot
    /// (FR-020c, FR-030, research R9).
    var usedModels: Set<String>? {
        snapshot?.usedModels
    }

    /// Fetches the LiteLLM price list and builds the preview of a provider
    /// import. Runs only from the Import menu, never from a timer or at
    /// launch (FR-034). `overrides` are the manual overrides shown on the
    /// Prices tab, which may not be saved yet. A failure is logged with its
    /// reason (no prices) unless the sheet was closed.
    func previewProviderImport(_ kind: ImportKind, overrides: [PriceEntry]) async throws -> (ProposedImport, PriceDiff) {
        do {
            #if AGENTTACHO_DEMO
            // The made-up price list bundled with the scenarios, never a
            // download (spec 024 FR-007).
            guard let url = Bundle.main.url(forResource: "litellm-prices", withExtension: "json", subdirectory: "demo") else {
                throw PriceImportError.unreadableFile("demo/litellm-prices.json is not in the app bundle")
            }
            let data = try Data(contentsOf: url)
            let origin = "demo"
            #else
            let importer = LiteLLMImporter()
            let data = try await importer.fetch()
            let origin = importer.url.absoluteString
            #endif
            let batch = try await Task.detached(priority: .userInitiated) {
                try LiteLLMImporter.batch(from: data, kind: kind, origin: origin, importedAt: Date())
            }.value
            let proposal = ProposedImport(batch: batch)
            return (proposal, diff(for: proposal, overrides: overrides))
        } catch {
            if !Task.isCancelled {
                log.append(source: "prices", message: "\(kind.displayName) import failed: \(error)", level: .error)
            }
            throw error
        }
    }

    /// Largest CSV file the import reads; a price table is a few kilobytes.
    static let maxCSVBytes = 5 * 1024 * 1024

    /// Reads a CSV file and builds the preview of a CSV import (FR-014 to
    /// FR-017b). The origin is the file name. Files over `maxCSVBytes` are
    /// rejected without reading the rest. A failure is logged with its reason.
    func previewCSVImport(url: URL, overrides: [PriceEntry]) throws -> (ProposedImport, PriceDiff) {
        do {
            // Read at most one byte more than the limit, so that the limit
            // holds even when the file size is not known up front.
            let data: Data
            do {
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                data = try handle.read(upToCount: AppModel.maxCSVBytes + 1) ?? Data()
            } catch {
                throw PriceImportError.unreadableFile(error.localizedDescription)
            }
            guard data.count <= AppModel.maxCSVBytes else {
                throw PriceImportError.unreadableFile("the file is larger than 5 MB")
            }
            guard let text = String(data: data, encoding: .utf8) else {
                throw PriceImportError.unreadableFile("the file is not UTF-8 text")
            }
            let proposal = try PriceCSV.parse(text, origin: url.lastPathComponent, importedAt: Date())
            return (proposal, diff(for: proposal, overrides: overrides))
        } catch {
            log.append(source: "prices", message: "CSV import of \(url.lastPathComponent) failed: \(error)", level: .error)
            throw error
        }
    }

    /// The preview diff of a proposed import against the stored imports,
    /// with the given manual overrides.
    func diff(for proposal: ProposedImport, overrides: [PriceEntry]) -> PriceDiff {
        PriceDiff.compute(current: importedPrices, proposed: proposal.batch, kind: proposal.batch.kind, builtIn: builtInPrices,
                          overrides: overrides, usedModels: usedModels)
    }

    /// Stores the proposed import, replacing an earlier import of the same
    /// kind only, then re-prices the session logs without calling the usage
    /// endpoint (FR-021, FR-023a, FR-033). `overrides` are the manual
    /// overrides the preview used, so the logged counts match it. A failed
    /// save throws `PriceImportError.saveFailed` and changes nothing (FR-026).
    func applyImport(_ proposal: ProposedImport, overrides: [PriceEntry]) throws {
        let current = importedPriceStore.current
        // The import time is the time the import is applied.
        let batch = PriceBatch(kind: proposal.batch.kind, origin: proposal.batch.origin, importedAt: Date(),
                               entries: proposal.batch.entries)
        let diff = PriceDiff.compute(current: current, proposed: batch, kind: batch.kind, builtIn: builtInPrices,
                                     overrides: overrides, usedModels: nil)
        do {
            try importedPriceStore.save(current.replacing(batch))
        } catch {
            log.append(source: "prices", message: "import of \(batch.kind.displayName) prices not saved: \(error.localizedDescription)")
            throw PriceImportError.saveFailed(error.localizedDescription)
        }
        importedPrices = importedPriceStore.current
        importedPricesNotice = nil
        log.append(source: "prices", message: "imported \(batch.entries.count) \(batch.kind.displayName) prices from \(batch.origin) "
                   + "(\(diff.newModels.count) new, \(diff.changed.count) changed, \(diff.removed.count) removed)")
        requestReprice()
    }

    /// What removing the stored import of `kind` would do: the removed
    /// models fall back to another price or become unpriced (FR-023, R8).
    func removalImpact(_ kind: ImportKind, overrides: [PriceEntry]) -> PriceDiff {
        PriceDiff.compute(current: importedPrices, proposed: nil, kind: kind, builtIn: builtInPrices,
                          overrides: overrides, usedModels: nil)
    }

    /// Removes the stored import of `kind` and re-prices without calling the
    /// usage endpoint (FR-023, FR-023a, FR-033). `overrides` are the manual
    /// overrides the confirmation used, so the logged count matches it. A
    /// failed save throws `PriceImportError.saveFailed` and changes nothing.
    func removeImport(_ kind: ImportKind, overrides: [PriceEntry]) throws {
        let impact = removalImpact(kind, overrides: overrides)
        do {
            try importedPriceStore.save(importedPriceStore.current.removing(kind))
        } catch {
            log.append(source: "prices", message: "removal of \(kind.displayName) prices not saved: \(error.localizedDescription)")
            throw PriceImportError.saveFailed(error.localizedDescription)
        }
        importedPrices = importedPriceStore.current
        importedPricesNotice = nil
        log.append(source: "prices", message: "removed \(kind.displayName) prices (\(impact.removed.count) models affected)")
        requestReprice()
    }

    /// Writes the effective price table with the given manual overrides (the
    /// table shown on the Prices tab) as CSV (FR-019). A write failure is
    /// logged and rethrown; the caller shows its reason (FR-024).
    func exportPrices(to url: URL, overrides: [PriceEntry]) throws {
        let table = effectivePrices(overrides: overrides)
        do {
            try Data(PriceCSV.export(table).utf8).write(to: url, options: .atomic)
        } catch {
            log.append(source: "prices", message: "CSV export failed: \(error.localizedDescription)")
            throw error
        }
        log.append(source: "prices", message: "exported \(table.entries.count) prices as CSV")
    }

    private func requestReprice() {
        let coordinator = self.coordinator
        Task { await coordinator.requestReprice() }
    }

    // MARK: Start at login (FR-035)

    var startAtLoginStatus: SMAppService.Status {
        SMAppService.mainApp.status
    }

    private func applyStartAtLogin(_ wanted: Bool) {
        // The demo build never registers as a login item (spec 024 FR-008).
        #if AGENTTACHO_DEMO
        return
        #else
        let service = SMAppService.mainApp
        let enabled = service.status == .enabled
        guard wanted != enabled else { return }
        do {
            if wanted {
                try service.register()
            } else {
                try service.unregister()
            }
            log.append(source: "app", message: "start at login \(wanted ? "enabled" : "disabled")")
        } catch {
            log.append(source: "app", message: "start at login could not be \(wanted ? "enabled" : "disabled"): \(error.localizedDescription)")
        }
        #endif
    }

    // MARK: Refresh plumbing

    private func startConsumingSnapshots() {
        let coordinator = self.coordinator
        consumerTask = Task { [weak self] in
            for await snapshot in coordinator.snapshots {
                guard let self else { return }
                self.apply(snapshot)
            }
        }
    }

    /// Reads the pace line from the coordinator (spec 016 FR-016).
    private func updatePaceStatus() {
        let coordinator = self.coordinator
        Task { [weak self] in
            let status = await coordinator.paceStatus()
            self?.paceStatus = status
        }
    }

    private func apply(_ snapshot: UsageSnapshot) {
        // The early result from saved values is not the first snapshot:
        // launch-time work waits for the first refresh (spec 010 FR-015).
        let firstSnapshot = !snapshot.isPreliminary && !sawRefreshResult
        if !snapshot.isPreliminary { sawRefreshResult = true }
        self.snapshot = snapshot
        configurationState = configStore.state
        let config = configuration
        refreshResults += 1
        updateCountdownPresentation()
        // The adaptive timer counts from the last refresh of any trigger and
        // the last endpoint calls, so every snapshot re-arms it (spec 016
        // FR-010, research R7).
        // A restart reads the pace line itself.
        if config.refreshIntervalSeconds != currentInterval || config.adaptiveRefresh != currentAdaptive || currentAdaptive {
            restartTimer(interval: config.refreshIntervalSeconds, adaptive: config.adaptiveRefresh)
        } else {
            updatePaceStatus()
        }
        // Starts the update schedule after launch from the loaded setting, and
        // follows hand edits of config.json (spec 013 FR-002).
        updater.apply(automatic: config.checksForUpdates)
        if loginItem.isDue(isPreliminary: snapshot.isPreliminary, isPlaceholder: configurationState.isPlaceholder) {
            // Reconcile the system state with the saved preference once per
            // launch, never with a placeholder (spec 050 FR-007).
            log.append(source: "app", message: "start at login: configured \(config.startAtLogin), system status \(startAtLoginStatus.rawValue)")
            applyStartAtLogin(config.startAtLogin)
        }
        if firstSnapshot {
            // Ask for notification permission now, not on the first crossing.
            notifications.prepare()
        }

        // Threshold notifications (FR-028): the first observation is the
        // baseline. The tracker skips saved Claude values (spec 010 FR-019).
        // They follow the refreshes that run; adaptive refresh adds none
        // for them (spec 016 FR-015).
        let crossings = thresholdTracker.observe(snapshot: snapshot, configuration: config)
        logNotificationNotes(thresholdTracker.takeNotes())
        if !crossings.isEmpty {
            for crossing in crossings {
                log.append(source: "notifications", message: "crossing: \(crossing.entityName) \(crossing.windowKind.displayName) \(crossing.threshold)% (now \(crossing.percent)%)")
            }
            notifications.send(crossings)
        }

        // Credential notifications (spec 014 FR-003 to FR-008): the tracker
        // skips the early result from saved values. The demo build sends
        // none (spec 024 FR-008).
        #if AGENTTACHO_DEMO
        demo?.snapshotApplied(snapshot, items: barItems, display: config.levelDisplay)
        #else
        let credentialEvents = credentialTracker.observe(snapshot: snapshot, configuration: config)
        logNotificationNotes(credentialTracker.takeNotes())
        if !credentialEvents.isEmpty {
            notifications.handle(credentialEvents)
        }
        // Free limit reset reminders, measured against the current clock;
        // the demo build sends none either (spec 033 FR-014, FR-018).
        let expiryEvents = resetTicketTracker.observe(snapshot: snapshot, configuration: config,
                                                      isPlaceholder: configurationState.isPlaceholder, now: Date())
        if !expiryEvents.isEmpty {
            notifications.handle(expiryEvents)
        }
        #endif
    }

    /// The trackers' lines for decisions that led to no notification (spec
    /// 050 FR-019, FR-020).
    private func logNotificationNotes(_ notes: [String]) {
        for note in notes {
            log.append(source: "notifications", message: note)
        }
    }

    /// Restarts the refresh timer (FR-024). With adaptive refresh off it is
    /// the fixed timer at `interval`, unchanged (spec 016 FR-002, SC-004).
    /// With it on, the timer sleeps until the coordinator's next scheduled
    /// refresh (spec 016 FR-010a, research R7) and is re-armed by the
    /// snapshot that refresh publishes.
    func restartTimer(interval: Int, adaptive: Bool) {
        currentInterval = max(interval, Configuration.minimumRefreshIntervalSeconds)
        currentAdaptive = adaptive
        // Before the first snapshot the configuration file is not loaded
        // yet, so the toggle is only the default: no system state is read.
        syncConditionsMonitor(adaptive: adaptive && snapshot != nil)
        timerTask?.cancel()
        let seconds = currentInterval
        let coordinator = self.coordinator
        let config = configuration
        guard adaptive else {
            timerTask = Task { [weak self] in
                // Switching off clears the pace and its line at once (spec
                // 016 FR-002, FR-016).
                await coordinator.configurationChanged(config)
                let status = await coordinator.paceStatus()
                self?.paceStatus = status
                await Self.runFixedTimer(seconds: seconds, coordinator: coordinator)
            }
            return
        }
        timerTask = Task { [weak self] in
            // The interval and the toggle take effect at once, without a
            // refresh (spec 016 plan Design Note 4).
            await coordinator.configurationChanged(config)
            let status = await coordinator.paceStatus()
            self?.paceStatus = status
            while !Task.isCancelled {
                guard let next = await coordinator.nextScheduledRefresh() else {
                    // The coordinator has adaptive refresh off: fixed timer.
                    await Self.runFixedTimer(seconds: seconds, coordinator: coordinator)
                    return
                }
                try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow)))
                if Task.isCancelled { break }
                await coordinator.requestRefresh(trigger: .scheduled)
                // The refresh's snapshot re-arms the timer; should none
                // arrive, ask again after one base interval.
                try? await Task.sleep(for: .seconds(seconds))
            }
        }
    }

    /// The fixed timer: one scheduled refresh every `seconds` (FR-024).
    private static func runFixedTimer(seconds: Int, coordinator: RefreshCoordinator) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(seconds))
            if Task.isCancelled { break }
            await coordinator.requestRefresh(trigger: .scheduled)
        }
    }

    private func observeWake() {
        let coordinator = self.coordinator
        let log = self.log
        let updater = self.updater
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            log.append(source: "app", message: "wake from sleep, refreshing")
            // The timer's sleep counts on during system sleep, so a tick due
            // then would follow the wake refresh at once and take a pending
            // quick retry's place. Restarting the interval at wake keeps
            // the quick retry (spec 010 FR-008, SC-001). The adaptive timer
            // only stops: its next time counts from the wake refresh, whose
            // snapshot re-arms it (spec 016 FR-014, research R7).
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.countdownTask != nil { self.updateCountdownPresentation() }
                if self.currentAdaptive {
                    self.timerTask?.cancel()
                    self.timerTask = nil
                } else {
                    self.restartTimer(interval: self.currentInterval, adaptive: false)
                }
            }
            Task { await coordinator.requestRefresh(trigger: .wake) }
            // A check that came due during sleep runs shortly after wake (spec 013 FR-001).
            Task { @MainActor in updater.handleWake() }
        }
    }

    /// A change of the system clock moves every countdown at once, so the
    /// bar and the subscription sections are presented again at the new
    /// wall clock and the next tick counts from there. Also without a
    /// visible countdown: a clock set back can bring one back (spec 046
    /// FR-008).
    private func observeClockChange() {
        clockObserver = NotificationCenter.default.addObserver(
            forName: .NSSystemClockDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateCountdownPresentation()
            }
        }
    }

    // MARK: System conditions (spec 016 FR-008 to FR-011)

    /// The system state is read only while adaptive refresh is on, as the
    /// README's security statement says (spec 016 FR-002, FR-020). Starting
    /// publishes the current state once.
    private func syncConditionsMonitor(adaptive: Bool) {
        if adaptive, conditionsMonitor == nil {
            let monitor = SystemConditionsMonitor { [weak self] conditions in
                self?.conditionsChanged(conditions)
            }
            conditionsMonitor = monitor
            monitor.start()
        } else if !adaptive, let monitor = conditionsMonitor {
            monitor.stop()
            conditionsMonitor = nil
        }
    }

    /// Hands the conditions to the coordinator, which decides the timer
    /// and the refresh on a return from idle (FR-002, FR-011, FR-019), and
    /// re-arms the adaptive timer when its interval changed (research R8).
    private func conditionsChanged(_ conditions: SystemConditions) {
        log.append(source: "app", message: "conditions: idle=\(conditions.idle), lowPower=\(conditions.lowPowerMode), thermal=\(conditions.thermalPressure)")
        let coordinator = self.coordinator
        Task { [weak self] in
            let rearm = await coordinator.setConditions(conditions)
            guard let self else { return }
            if rearm && self.currentAdaptive {
                self.restartTimer(interval: self.currentInterval, adaptive: true)
            } else {
                self.paceStatus = await coordinator.paceStatus()
            }
        }
    }
}
