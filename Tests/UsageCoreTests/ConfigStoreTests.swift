import Foundation
import Testing
@testable import UsageCore

func makeTempDirectory(_ name: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("agenttacho-tests-\(name)-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Suite struct ConfigStoreTests {
    /// spec 038 FR-008: Settings' save refuses an invalid pattern and
    /// leaves the file as it is; load keeps the condition and notes it once;
    /// `update` (the dropdown's choices) still works.
    @Test func invalidPatternLoadsButIsNeverSaved() throws {
        let dir = try makeTempDirectory("store-invalid-pattern")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        try Data(SessionKindStorageTests.json(
            #""sessionKind": "otherProvider", "condition": { "field": "model", "operator": "regex", "text": "^gateway-(a" }"#).utf8).write(to: file)
        let store = ConfigStore(fileURL: file)
        let (loaded, error) = store.load()
        #expect(error == nil)
        #expect(loaded.accounts[0].kind.tokenBased?.condition == MatchCondition(field: .model, operator: .regex, text: "^gateway-(a"))
        #expect(store.takeLoadNotes().count == 1)
        _ = store.load()
        #expect(store.takeLoadNotes().isEmpty)

        let before = try Data(contentsOf: file)
        var edited = loaded
        edited.refreshIntervalSeconds += 60
        #expect(throws: ConfigurationError(kind: .condition, message: #"Account "Lab gateway": the regular expression is not valid"#)) {
            try store.save(edited)
        }
        #expect(try Data(contentsOf: file) == before)

        let updated = try store.update { config in
            var c = config
            c.refreshIntervalSeconds += 60
            return c
        }
        #expect(updated?.refreshIntervalSeconds == loaded.refreshIntervalSeconds + 60)

        var fixed = loaded
        fixed.accounts[0].kind = .tokenBased({
            var settings = loaded.accounts[0].kind.tokenBased!
            settings.condition = MatchCondition(field: .model, operator: .regex, text: "^gateway-(a|b)/")
            return settings
        }())
        try store.save(fixed)
        #expect(String(decoding: try Data(contentsOf: file), as: UTF8.self).contains(#""operator" : "regex""#))
    }

    /// spec 038 edge case "OpenCode Other provider without a condition": a
    /// hand-edited file loads, Settings' save refuses it until a condition
    /// is set, and `update` keeps working.
    @Test func openCodeOtherProviderWithoutAConditionLoadsButIsNotSaved() throws {
        let dir = try makeTempDirectory("store-opencode-other")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        try Data(SessionKindStorageTests.json(#""harness": "openCode", "sessionKind": "otherProvider""#).utf8).write(to: file)
        let store = ConfigStore(fileURL: file)
        let (loaded, error) = store.load()
        #expect(error == nil)
        #expect(loaded.accounts[0].kind.tokenBased?.sessionKind == .openCodeOtherProvider)
        #expect(store.takeLoadNotes().isEmpty)
        #expect(throws: ConfigurationError(kind: .condition, message: #"Account "Lab gateway": the condition needs a text"#)) {
            try store.save(loaded)
        }
        let updated = try store.update { config in
            var c = config
            c.refreshIntervalSeconds += 60
            return c
        }
        #expect(updated?.refreshIntervalSeconds == loaded.refreshIntervalSeconds + 60)
        var fixed = loaded
        fixed.accounts[0].kind = .tokenBased({
            var settings = loaded.accounts[0].kind.tokenBased!
            settings.condition = MatchCondition(field: .model, operator: .contains, text: "glm")
            return settings
        }())
        try store.save(fixed)
        #expect(String(decoding: try Data(contentsOf: file), as: UTF8.self).contains(#""condition""#))
    }

    /// Spec 004 FR-007: loading a legacy file with labels does not rewrite
    /// it; saving writes no labels, and reloading gives the same entries
    /// (US4 scenario 3).
    @Test func legacyFileIsRewrittenOnlyOnSave() throws {
        let dir = try makeTempDirectory("store-legacy")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let original = Data(LegacyIconDecodingTests.legacyJSON.utf8)
        try original.write(to: file)

        let store = ConfigStore(fileURL: file)
        let (loaded, error) = store.load()
        #expect(error == nil)
        #expect(try Data(contentsOf: file) == original)

        try store.save(loaded)
        let saved = try Data(contentsOf: file)
        #expect(!String(decoding: saved, as: UTF8.self).contains("\"label\""))

        let (reloaded, reloadError) = ConfigStore(fileURL: file).load()
        #expect(reloadError == nil)
        #expect(reloaded.accounts == loaded.accounts)
        #expect(reloaded.groups == loaded.groups)
    }

    @Test func saveThenLoadRoundTrip() throws {
        let dir = try makeTempDirectory("store")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let store = ConfigStore(fileURL: file)
        let config = try decodeConfig(contractExampleJSON)
        try store.save(config)
        #expect(FileManager.default.fileExists(atPath: file.path))

        let fresh = ConfigStore(fileURL: file)
        let (loaded, error) = fresh.load()
        #expect(error == nil)
        #expect(loaded == config)
    }

    @Test func saveRejectsInvalidConfiguration() throws {
        let dir = try makeTempDirectory("store-invalid")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let store = ConfigStore(fileURL: file)
        var config = try decodeConfig(contractExampleJSON)
        config.refreshIntervalSeconds = 10
        #expect(throws: ConfigurationError.self) { try store.save(config) }
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func invalidJSONKeepsLastValidConfiguration() throws {
        let dir = try makeTempDirectory("store-json")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let store = ConfigStore(fileURL: file)
        let config = try decodeConfig(contractExampleJSON)
        try store.save(config)
        _ = store.load()

        try Data("{ not json".utf8).write(to: file)
        try bumpModificationDate(file)
        let (kept, error) = store.load()
        #expect(kept == config)
        #expect(error?.kind == .decoding)

        // The error is reported again on the next load while the file stays broken.
        let (kept2, error2) = store.load()
        #expect(kept2 == config)
        #expect(error2 != nil)
    }

    @Test func validationFailureKeepsLastValidConfiguration() throws {
        let dir = try makeTempDirectory("store-validate")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let store = ConfigStore(fileURL: file)
        let config = try decodeConfig(contractExampleJSON)
        try store.save(config)
        _ = store.load()

        let broken = contractExampleJSON.replacingOccurrences(of: "\"refreshIntervalSeconds\": 300", with: "\"refreshIntervalSeconds\": 5")
        try Data(broken.utf8).write(to: file)
        try bumpModificationDate(file)
        let (kept, error) = store.load()
        #expect(kept == config)
        #expect(error?.kind == .refreshInterval)

        // Fixing the file clears the error.
        try Data(contractExampleJSON.utf8).write(to: file)
        try bumpModificationDate(file, by: 4)
        let (fixed, error3) = store.load()
        #expect(error3 == nil)
        #expect(fixed == config)
    }

    @Test func reloadsOnlyWhenModificationDateChanges() throws {
        let dir = try makeTempDirectory("store-mtime")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let store = ConfigStore(fileURL: file)
        try Data(contractExampleJSON.utf8).write(to: file)
        let (first, _) = store.load()
        #expect(first.refreshIntervalSeconds == 300)

        // Change the contents but restore the previous modification date.
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        let mtime = attrs[.modificationDate] as! Date
        let edited = contractExampleJSON.replacingOccurrences(of: "\"refreshIntervalSeconds\": 300", with: "\"refreshIntervalSeconds\": 120")
        try Data(edited.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: mtime], ofItemAtPath: file.path)
        let (second, _) = store.load()
        #expect(second.refreshIntervalSeconds == 300)

        try bumpModificationDate(file)
        let (third, _) = store.load()
        #expect(third.refreshIntervalSeconds == 120)
    }

    @Test func createsDefaultWhenFileMissing() throws {
        let dir = try makeTempDirectory("store-default")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("nested/config.json")
        let store = ConfigStore(fileURL: file, makeDefault: {
            ConfigStore.makeDefault(hasDefaultCredentials: true)
        })
        let (config, error) = store.load()
        #expect(error == nil)
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(config.refreshIntervalSeconds == 300)
        #expect(config.weekFallback == .monday)
        #expect(config.accounts.count == 1)
        #expect(config.accounts[0].icon == IconDefaults.subscription)
        #expect(config.accounts[0].kind.subscription?.credentialDirectory == "~/.claude")
        #expect(config.accounts[0].kind.subscription?.shownInBar == true)

        let none = ConfigStore.makeDefault(hasDefaultCredentials: false)
        #expect(none.accounts.isEmpty)
        try none.validate()
    }

    /// Spec 003 FR-003, FR-004, US4 scenario 2: loading a legacy file does not
    /// rewrite it; saving writes the new form, which reloads to equal groups.
    @Test func legacyFileIsOnlyRewrittenOnSave() throws {
        let dir = try makeTempDirectory("store-legacy")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let legacyBytes = Data(contractExampleJSON.utf8)
        try legacyBytes.write(to: file)

        let store = ConfigStore(fileURL: file)
        let (loaded, error) = store.load()
        #expect(error == nil)
        #expect(loaded.groups.map(\.period) == [.weekly])
        #expect(loaded.groups.map(\.budgetUSD) == [60])
        #expect(try Data(contentsOf: file) == legacyBytes)
        _ = store.load()
        #expect(try Data(contentsOf: file) == legacyBytes)

        try store.save(loaded)
        let saved = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        #expect(saved.contains("\"period\""))
        #expect(saved.contains("\"budgetUSD\""))
        #expect(!saved.contains("weeklyBudgetUSD"))

        let (reloaded, reloadError) = ConfigStore(fileURL: file).load()
        #expect(reloadError == nil)
        #expect(reloaded.groups == loaded.groups)
        #expect(reloaded == loaded)
    }

    /// Spec 012 FR-003: an unknown level color is a load note, handed out
    /// once per file read, never a configuration error.
    @Test func unknownLevelColorYieldsOneLoadNote() throws {
        let dir = try makeTempDirectory("store-notes")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let json = currentExampleJSON.replacingOccurrences(of: "\"startAtLogin\": false,",
                                                            with: "\"startAtLogin\": false,\n  \"levelColor\": \"rainbow\",")
        try Data(json.utf8).write(to: file)

        let store = ConfigStore(fileURL: file)
        let (loaded, error) = store.load()
        #expect(error == nil)
        #expect(loaded.levelColor == .text)
        let notes = store.takeLoadNotes()
        #expect(notes.count == 1)
        #expect(notes.first?.contains("rainbow") == true)
        #expect(store.takeLoadNotes().isEmpty)

        // An unchanged file is not read again, so no new note.
        _ = store.load()
        #expect(store.takeLoadNotes().isEmpty)

        // A changed file is read again and yields its note again.
        try bumpModificationDate(file)
        _ = store.load()
        #expect(store.takeLoadNotes().count == 1)
    }

    @Test func validFileYieldsNoLoadNotes() throws {
        let dir = try makeTempDirectory("store-no-notes")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        try Data(currentExampleJSON.utf8).write(to: file)
        let store = ConfigStore(fileURL: file)
        let (_, error) = store.load()
        #expect(error == nil)
        #expect(store.takeLoadNotes().isEmpty)
    }

    /// Notes are kept only when the file decodes and validates.
    @Test func invalidFileWithUnknownLevelColorYieldsErrorAndNoNotes() throws {
        let dir = try makeTempDirectory("store-notes-invalid")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let json = contractExampleJSON
            .replacingOccurrences(of: "\"startAtLogin\": false,", with: "\"startAtLogin\": false,\n  \"levelColor\": \"rainbow\",")
            .replacingOccurrences(of: "\"refreshIntervalSeconds\": 300", with: "\"refreshIntervalSeconds\": 5")
        try Data(json.utf8).write(to: file)
        let store = ConfigStore(fileURL: file)
        let (_, error) = store.load()
        #expect(error?.kind == .refreshInterval)
        #expect(store.takeLoadNotes().isEmpty)
    }

    /// Spec 034 FR-011, FR-012: a stored file with the dropped global
    /// lists hands out their notes once, and a save writes neither key.
    @Test func legacyDirectoryKeysAreNotedOnceAndDroppedOnSave() throws {
        let dir = try makeTempDirectory("store-legacy-dirs")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let json = contractExampleJSON.replacingOccurrences(of: "\"startAtLogin\": false,",
                                                            with: "\"startAtLogin\": false,\n  \"codexHomes\": [\"~/.codex-lab\"],")
        try Data(json.utf8).write(to: file)

        let store = ConfigStore(fileURL: file)
        let (loaded, error) = store.load()
        #expect(error == nil)
        #expect(store.takeLoadNotes() == [
            #"account "Claude Code via Vertex" migrated from provider vertex to Claude Code, sessions Vertex"#,
            #"logDirectories entry "~/profiles/acme/claude" is no longer read; set it as the Claude Code directory of an account in Settings > Accounts"#,
            #"codexHomes entry "~/.codex-lab" is no longer read; set it as the Codex home of an account in Settings > Accounts"#,
        ])
        #expect(store.takeLoadNotes().isEmpty)

        try store.save(loaded)
        let saved = try String(contentsOf: file, encoding: .utf8)
        #expect(!saved.contains("logDirectories"))
        #expect(!saved.contains("codexHomes"))
        // After the save the notes stop.
        let reloaded = ConfigStore(fileURL: file)
        _ = reloaded.load()
        #expect(reloaded.takeLoadNotes().isEmpty)
    }

    /// Spec 035 FR-006, FR-007, FR-013: refused entries and a value that is
    /// not a list hand out their notes once, the loaded configuration is
    /// valid, and a save writes neither.
    @Test func refusedSessionDirectoriesAreNotedOnceAndDroppedOnSave() throws {
        let dir = try makeTempDirectory("store-additional-dirs")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let json = currentExampleJSON
            .replacingOccurrences(of: "\"credentialDirectory\": \"~/.claude\",",
                                  with: "\"credentialDirectory\": \"~/.claude\", \"additionalSessionDirectories\": [\"~/.claude-lab\", \"~/*/claude\"],")
            .replacingOccurrences(of: "\"groupId\": \"grp-vertex\",", with: "\"groupId\": \"grp-vertex\", \"additionalSessionDirectories\": \"~/x\",")
            .replacingOccurrences(of: "\"startAtLogin\": false,",
                                  with: "\"startAtLogin\": false,\n  \"openCodeDirectories\": [\"agent-sessions/*/opencode\", \"opencode-lab\"],")
        try Data(json.utf8).write(to: file)

        let store = ConfigStore(fileURL: file)
        let (loaded, error) = store.load()
        #expect(error == nil)
        #expect(store.takeLoadNotes() == [
            #"openCodeDirectories entry "agent-sessions/*/opencode" is refused (it must start with ~/ or /), ignored"#,
            #"additionalSessionDirectories entry "~/*/claude" of account "Claude Max" is refused (* may not stand for a whole folder directly under the home folder or /), ignored"#,
            #"additionalSessionDirectories of account "Claude Code via Vertex" is not readable, ignored"#,
        ])
        #expect(store.takeLoadNotes().isEmpty)
        try loaded.validate()
        #expect(loaded.accounts[0].kind.additionalSessionDirectories == ["~/.claude-lab"])
        #expect(loaded.openCodeDirectories == ["opencode-lab"])

        try store.save(loaded)
        let saved = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let accounts = try #require(saved["accounts"] as? [[String: Any]])
        #expect(accounts[0]["additionalSessionDirectories"] as? [String] == ["~/.claude-lab"])
        #expect(accounts[1]["additionalSessionDirectories"] == nil)
        #expect(saved["openCodeDirectories"] as? [String] == ["opencode-lab"])
        let reloaded = ConfigStore(fileURL: file)
        _ = reloaded.load()
        #expect(reloaded.takeLoadNotes().isEmpty)
    }

    // MARK: update (spec 027 FR-010, FR-011)

    /// spec 040 FR-015: a new Claude identity survives a save and a reload.
    @Test func newClaudeIdentitySurvivesSaveAndReload() throws {
        let dir = try makeTempDirectory("store-identity")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let store = ConfigStore(fileURL: file)
        try store.save(try decodeConfig(contractExampleJSON))
        let daily = HeadlineChoice.claude(ClaudeWindow(rawValue: "limit:daily_all"))
        _ = try store.update { $0.settingHeadline(daily, accountId: "acc-max") }
        let (reloaded, error) = ConfigStore(fileURL: file).load()
        #expect(error == nil)
        #expect(reloaded.account(id: "acc-max")?.kind.subscription?.headlineWindow == daily)
        #expect(try String(contentsOf: file, encoding: .utf8).contains("\"limit:daily_all\""))
    }

    /// A click in the dropdown builds on the file on disk: a hand edit made
    /// since the last read is kept, not written over with the old copy.
    @Test func updateKeepsAHandEditMadeSinceTheLastRead() throws {
        let dir = try makeTempDirectory("store-update-edit")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let store = ConfigStore(fileURL: file)
        try store.save(try decodeConfig(contractExampleJSON))

        let edited = contractExampleJSON.replacingOccurrences(of: "\"refreshIntervalSeconds\": 300", with: "\"refreshIntervalSeconds\": 600")
        try Data(edited.utf8).write(to: file)
        try bumpModificationDate(file)

        let updated = try store.update { $0.settingHeadline(.claude(.fiveHour), accountId: "acc-max") }
        #expect(updated?.refreshIntervalSeconds == 600)
        #expect(updated?.account(id: "acc-max")?.kind.subscription?.headlineWindow == .claude(.fiveHour))
        let (reloaded, error) = ConfigStore(fileURL: file).load()
        #expect(error == nil)
        #expect(reloaded.refreshIntervalSeconds == 600)
        #expect(reloaded.account(id: "acc-max")?.kind.subscription?.headlineWindow == .claude(.fiveHour))
        #expect(store.current == updated)
    }

    /// A broken file on disk is never written over by a click; the error
    /// is thrown and the file stays as the user left it.
    @Test func updateLeavesABrokenFileAlone() throws {
        let dir = try makeTempDirectory("store-update-broken")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let store = ConfigStore(fileURL: file)
        try store.save(try decodeConfig(contractExampleJSON))
        _ = store.load()

        let broken = Data("{ not json".utf8)
        try broken.write(to: file)
        try bumpModificationDate(file)

        #expect(throws: ConfigurationError.self) {
            _ = try store.update { $0.settingHeadline(.claude(.fiveHour), accountId: "acc-max") }
        }
        #expect(try Data(contentsOf: file) == broken)
    }

    /// A file deleted after a load is not recreated by a click.
    @Test func updateDoesNotRecreateAMissingFile() throws {
        let dir = try makeTempDirectory("store-update-missing")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let store = ConfigStore(fileURL: file)
        try store.save(try decodeConfig(contractExampleJSON))
        try FileManager.default.removeItem(at: file)

        #expect(throws: ConfigurationError.self) {
            _ = try store.update { $0.settingHeadline(.claude(.fiveHour), accountId: "acc-max") }
        }
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    /// The notes of a hand edit read by a click still reach the log.
    @Test func updateKeepsTheLoadNotesOfAHandEdit() throws {
        let dir = try makeTempDirectory("store-update-notes")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let store = ConfigStore(fileURL: file)
        try store.save(try decodeConfig(currentExampleJSON))

        let edited = currentExampleJSON.replacingOccurrences(of: "\"startAtLogin\": false,", with: "\"startAtLogin\": false,\n  \"levelColor\": \"rainbow\",")
        try Data(edited.utf8).write(to: file)
        try bumpModificationDate(file)

        _ = try store.update { $0.settingHeadline(.claude(.fiveHour), accountId: "acc-max") }
        #expect(store.takeLoadNotes().count == 1)
    }

    /// A change that leaves the configuration as it is writes nothing.
    @Test func updateWithoutAChangeWritesNothing() throws {
        let dir = try makeTempDirectory("store-update-same")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let store = ConfigStore(fileURL: file)
        try store.save(try decodeConfig(contractExampleJSON))
        try bumpModificationDate(file, by: -10)
        let before = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date

        let updated = try store.update { $0.settingHeadline(nil, accountId: "acc-max") }
        #expect(updated == nil)
        let after = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
        #expect(after == before)
    }

    // MARK: Reading reliably (spec 050 FR-001, FR-006, research R4)

    /// A file whose permissions were fixed is read again although its
    /// modification date did not change (spec 050 FR-006).
    @Test func aFileThatBecameReadableIsReadWithoutANewDate() throws {
        let dir = try makeTempDirectory("store-readable")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        try Data(currentExampleJSON.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        let store = ConfigStore(fileURL: file)
        #expect(store.load().1?.kind == .io)
        #expect(store.load().1 != nil)

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        let (loaded, error) = store.load()
        #expect(error == nil)
        #expect(loaded.accounts.count == 2)
    }

    /// The same after a valid read: the date is the one already loaded, but
    /// the failed read in between keeps the error until the file can be read
    /// (spec 050 FR-006).
    @Test func aFileThatBecameUnreadableStaysAnErrorWithoutANewDate() throws {
        let (store, file, dir) = try loadedStore("store-unreadable-later", Self.settingsBase())
        defer { try? FileManager.default.removeItem(at: dir) }
        let change = SettingsChange(base: store.current, window: Self.changed(store.current) { $0.refreshIntervalSeconds = 600 })
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        #expect(throws: ConfigurationError.self) { try store.applySettings(change) }
        #expect(store.load().1?.kind == .io)
        #expect(store.load().1?.kind == .io)

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        #expect(store.load().1 == nil)
        #expect(try store.applySettings(change).written)
    }

    /// A folder that cannot be searched hides whether there is a file, so it
    /// is a broken file, not a missing one: the placeholder stands in and
    /// nothing is created (spec 050 FR-006, FR-007).
    @Test func aFileThatCannotBeLookedUpIsBrokenNotMissing() throws {
        let dir = try makeTempDirectory("store-unsearchable")
        let folder = dir.appendingPathComponent("locked")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: dir)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("config.json")
        try Data(currentExampleJSON.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: folder.path)
        let store = ConfigStore(fileURL: file)
        #expect(store.load().1?.kind == .io)
        #expect(store.state.isPlaceholder)
        #expect(throws: ConfigurationError.self) {
            try store.applySettings(SettingsChange(base: store.current, window: Self.changed(store.current) { $0.refreshIntervalSeconds = 600 },
                                                   baseIsPlaceholder: true))
        }

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        #expect(try Data(contentsOf: file) == Data(currentExampleJSON.utf8))
        #expect(store.load().1 == nil)
        #expect(!store.state.isPlaceholder)
        #expect(store.current.accounts.count == 2)
    }

    /// Config.json as a link: an edit of the target is noticed, and a save
    /// writes the target and keeps the link (spec 050 FR-001).
    @Test func aSymbolicLinkIsFollowedAndKept() throws {
        let dir = try makeTempDirectory("store-link")
        defer { try? FileManager.default.removeItem(at: dir) }
        let target = dir.appendingPathComponent("dotfiles/tacho.json")
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(currentExampleJSON.utf8).write(to: target)
        let file = dir.appendingPathComponent("config.json")
        // Relative, as `ln -s` and dotfile managers write it.
        try FileManager.default.createSymbolicLink(atPath: file.path, withDestinationPath: "dotfiles/tacho.json")
        let store = ConfigStore(fileURL: file)
        #expect(store.load().1 == nil)

        try Data(Self.exampleWithInterval(600).utf8).write(to: target)
        try bumpModificationDate(target)
        var config = store.load().0
        #expect(config.refreshIntervalSeconds == 600)

        config.refreshIntervalSeconds = 900
        try store.save(config)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.path) == "dotfiles/tacho.json")
        #expect(try decodeConfig(String(contentsOf: target, encoding: .utf8)).refreshIntervalSeconds == 900)

        _ = try store.update { $0.settingHeadline(.claude(.fiveHour), accountId: "acc-max") }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.path) == "dotfiles/tacho.json")
        #expect(try String(contentsOf: target, encoding: .utf8).contains("headlineWindow"))
    }

    /// A link pointed to another file with the same date counts as changed
    /// (spec 050 FR-001).
    @Test func aRetargetedLinkIsReadAgain() throws {
        let dir = try makeTempDirectory("store-retarget")
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = dir.appendingPathComponent("a.json"), second = dir.appendingPathComponent("b.json")
        try Data(currentExampleJSON.utf8).write(to: first)
        try Data(Self.exampleWithInterval(600).utf8).write(to: second)
        let date = Date(timeIntervalSince1970: 1)
        for url in [first, second] {
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        }
        let file = dir.appendingPathComponent("config.json")
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: first)
        let store = ConfigStore(fileURL: file)
        #expect(store.load().0.refreshIntervalSeconds == 300)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: second)
        #expect(store.load().0.refreshIntervalSeconds == 600)
    }

    /// A link without a target is a broken file: nothing is created (spec
    /// 050, Terms, FR-006).
    @Test func aDanglingLinkAtLaunchCreatesNothing() throws {
        let dir = try makeTempDirectory("store-dangling")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let target = dir.appendingPathComponent("gone.json")
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
        let store = ConfigStore(fileURL: file)
        #expect(store.load().1?.kind == .io)
        #expect(store.state.isPlaceholder)
        #expect(throws: ConfigurationError.self) { _ = try store.update { $0.settingHeadline(.claude(.fiveHour), accountId: "acc-max") } }
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.path) == target.path)

        try Data(currentExampleJSON.utf8).write(to: target)
        #expect(store.load().1 == nil)
        #expect(!store.state.isPlaceholder)
    }

    /// A click reads the bytes whatever the date says; unchanged bytes hand
    /// out no load notes again, and neither does the next refresh, although
    /// the date is new (research R4).
    @Test func aForcedReadOfUnchangedBytesHandsOutNoNotesAgain() throws {
        let dir = try makeTempDirectory("store-forced")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        try Data(contractExampleJSON.utf8).write(to: file)
        let store = ConfigStore(fileURL: file)
        _ = store.load()
        #expect(!store.takeLoadNotes().isEmpty)

        try bumpModificationDate(file)
        #expect(try store.update { $0 } == nil)
        #expect(store.takeLoadNotes().isEmpty)
        _ = store.load()
        #expect(store.takeLoadNotes().isEmpty)
    }

    /// A click sees an edit that kept the modification date (spec 050
    /// FR-006, research R4).
    @Test func aForcedReadSeesAnEditWithTheSameDate() throws {
        let dir = try makeTempDirectory("store-same-date")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        try Data(currentExampleJSON.utf8).write(to: file)
        let store = ConfigStore(fileURL: file)
        _ = store.load()
        let date = try #require(try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date)
        try Data(Self.exampleWithInterval(600).utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        #expect(try store.update { $0.settingHeadline(.claude(.fiveHour), accountId: "acc-max") }?.refreshIntervalSeconds == 600)
    }

    // MARK: Placeholder configuration (spec 050 FR-007, research R5)

    @Test func aFileBrokenAtLaunchIsAPlaceholderUntilTheFirstValidRead() throws {
        let dir = try makeTempDirectory("store-placeholder")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        try Data("{ not json".utf8).write(to: file)
        let store = ConfigStore(fileURL: file, makeDefault: { ConfigStore.makeDefault(hasDefaultCredentials: true) })
        #expect(store.load().1 != nil)
        #expect(store.state.isPlaceholder)
        #expect(store.state.configuration.accounts.count == 1)

        try Data(currentExampleJSON.utf8).write(to: file)
        #expect(store.load().1 == nil)
        #expect(!store.state.isPlaceholder)
        #expect(store.state.configuration == store.current)

        // Broken later on: the last valid configuration is the user's.
        try Data("{ not json".utf8).write(to: file)
        try bumpModificationDate(file)
        #expect(store.load().1 != nil)
        #expect(!store.state.isPlaceholder)
    }

    @Test func aMissingFileAtFirstLaunchIsNoPlaceholder() throws {
        let dir = try makeTempDirectory("store-first-launch")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ConfigStore(fileURL: dir.appendingPathComponent("config.json"))
        #expect(store.load().1 == nil)
        #expect(!store.state.isPlaceholder)
    }

    @Test func aFileBrokenAtLaunchAndThenDeletedStaysAPlaceholder() throws {
        let dir = try makeTempDirectory("store-placeholder-deleted")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        try Data("{ not json".utf8).write(to: file)
        let store = ConfigStore(fileURL: file)
        _ = store.load()
        try FileManager.default.removeItem(at: file)
        #expect(store.load().1 != nil)
        #expect(store.state.isPlaceholder)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    static func exampleWithInterval(_ seconds: Int) -> String {
        currentExampleJSON.replacingOccurrences(of: "\"refreshIntervalSeconds\": 300", with: "\"refreshIntervalSeconds\": \(seconds)")
    }

    /// FR-007: the login item waits for the first refresh with a valid file
    /// and is reconciled once.
    @Test func theLoginItemIsReconciledOnceAndNeverOnThePlaceholder() {
        var loginItem = LoginItemReconciliation()
        let results = [(true, false), (false, true), (true, true), (false, true), (false, false), (false, false), (false, true)]
            .map { loginItem.isDue(isPreliminary: $0.0, isPlaceholder: $0.1) }
        #expect(results == [false, false, false, false, true, false, false])
    }

    // MARK: applySettings (spec 050 FR-001 to FR-006)

    /// A store that has read `config` from a file in a new folder.
    private func loadedStore(_ name: String, _ config: Configuration) throws -> (store: ConfigStore, file: URL, dir: URL) {
        let dir = try makeTempDirectory(name)
        let file = dir.appendingPathComponent("config.json")
        try writeByHand(config, to: file)
        let store = ConfigStore(fileURL: file)
        #expect(store.load().1 == nil)
        _ = store.takeLoadNotes()
        return (store, file, dir)
    }

    /// A hand edit: other bytes and another date, not through the store.
    private func writeByHand(_ config: Configuration, to file: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(config).write(to: file)
        try bumpModificationDate(file)
    }

    private func onDisk(_ file: URL) throws -> Configuration {
        try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: file))
    }

    private static func settingsBase() -> Configuration { ConfigurationMergeTests.base() }

    private static func changed(_ config: Configuration, _ change: (inout Configuration) -> Void) -> Configuration {
        ConfigurationMergeTests.changed(config, change)
    }

    /// US1 scenario 1: an account added by hand and an interval changed in
    /// Settings before the next refresh are both in the file.
    @Test func aHandEditAndASettingsChangeAreBothInTheFile() throws {
        let base = Self.settingsBase()
        let (store, file, dir) = try loadedStore("apply-both", base)
        defer { try? FileManager.default.removeItem(at: dir) }
        try writeByHand(Self.changed(base) { $0.accounts.append(ArrangementReconcileTests.newSubscription("hand")) }, to: file)

        let result = try store.applySettings(SettingsChange(base: base, window: Self.changed(base) { $0.refreshIntervalSeconds = 600 }))
        #expect(result.written)
        #expect(result.conflicts.isEmpty)
        #expect(result.before.refreshIntervalSeconds == 300)
        #expect(result.before.account(id: "hand") != nil)
        let saved = try onDisk(file)
        #expect(saved.refreshIntervalSeconds == 600)
        #expect(saved.account(id: "hand") != nil)
        #expect(saved == result.configuration)
        #expect(store.current == result.configuration)
    }

    /// SC-001 in the file: each top-level setting changed by hand and the
    /// next one in Settings.
    @Test func everySettingChangedByHandSurvivesASettingsChange() throws {
        let base = Self.settingsBase()
        let all = (ConfigurationMergeTests.settings + ConfigurationMergeTests.lists)
        for (index, byHand) in all.enumerated() {
            let inSettings = all[(index + 1) % all.count]
            let (store, file, dir) = try loadedStore("apply-pairs", base)
            defer { try? FileManager.default.removeItem(at: dir) }
            try writeByHand(Self.changed(base, byHand.one), to: file)
            let result = try store.applySettings(SettingsChange(base: base, window: Self.changed(base, inSettings.one)))
            let both = Self.changed(Self.changed(base, byHand.one), inSettings.one)
            #expect(result.conflicts.isEmpty, "\(byHand.key) by hand, \(inSettings.key) in Settings")
            #expect(try ConfigurationMerge.isSame(onDisk(file), both), "\(byHand.key) by hand, \(inSettings.key) in Settings")
        }
    }

    /// US1 scenarios 3 and 4: the Settings value wins and is named, and
    /// different accounts are no conflict.
    @Test func aConflictIsNamedAndDifferentAccountsAreNone() throws {
        let base = Self.settingsBase()
        let (store, file, dir) = try loadedStore("apply-conflict", base)
        defer { try? FileManager.default.removeItem(at: dir) }
        try writeByHand(Self.changed(base) {
            $0.levelColor = .off
            $0.accounts[0].displayName = "By hand"
        }, to: file)
        let window = Self.changed(base) {
            $0.levelColor = .pill
            $0.accounts[2].displayName = "In Settings"
        }
        let result = try store.applySettings(SettingsChange(base: base, window: window, carriedConflicts: ["displayDirection"]))
        #expect(result.conflicts == ["displayDirection", "levelColor"])
        let saved = try onDisk(file)
        #expect(saved.levelColor == .pill)
        #expect(saved.accounts.map(\.displayName) == ["By hand", "Member one", "In Settings"])
    }

    /// US1 scenario 5, SC-002: a broken file is never written, and the
    /// error is the read error.
    @Test func aBrokenFileStaysByteForByte() throws {
        let base = Self.settingsBase()
        let (store, file, dir) = try loadedStore("apply-broken", base)
        defer { try? FileManager.default.removeItem(at: dir) }
        let window = Self.changed(base) { $0.refreshIntervalSeconds = 600 }
        for broken in ["{ not json", "{ \"refreshIntervalSeconds\": 5 }", "{ \"startAtLogin\": \"yes\" }", ""] {
            try Data(broken.utf8).write(to: file)
            let error = #expect(throws: ConfigurationError.self) { try store.applySettings(SettingsChange(base: base, window: window)) }
            #expect(try Data(contentsOf: file) == Data(broken.utf8))
            #expect(store.load().1 == error)
            #expect(store.current == base)
            #expect(try Data(contentsOf: file) == Data(broken.utf8))
        }
        // Repaired without another date: the next change goes through.
        try writeByHand(base, to: file)
        #expect(try store.applySettings(SettingsChange(base: base, window: window)).written)
    }

    /// Broken at launch: refused until it is repaired; then the edit of a
    /// placeholder account is discarded and the others are applied (FR-004).
    @Test func aFileBrokenAtLaunchIsWrittenOnlyOnceItIsValid() throws {
        let dir = try makeTempDirectory("apply-placeholder")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let broken = Data("{ not json".utf8)
        try broken.write(to: file)
        let store = ConfigStore(fileURL: file, makeDefault: { ConfigStore.makeDefault(hasDefaultCredentials: true) })
        _ = store.load()
        let state = store.state
        #expect(state.isPlaceholder)
        let change = SettingsChange(base: state.configuration, window: Self.changed(state.configuration) {
            $0.accounts[0].displayName = "Edited"
            $0.refreshIntervalSeconds = 600
        }, baseIsPlaceholder: true)
        #expect(throws: ConfigurationError.self) { try store.applySettings(change) }
        #expect(try Data(contentsOf: file) == broken)
        // A relaunch leaves it alone too (SC-002).
        _ = ConfigStore(fileURL: file).load()
        #expect(try Data(contentsOf: file) == broken)

        // Deleted: there is no valid configuration to start from, so it is
        // refused as well and nothing is created.
        try FileManager.default.removeItem(at: file)
        #expect(throws: ConfigurationError.self) { try store.applySettings(change) }
        #expect(!FileManager.default.fileExists(atPath: file.path))

        try writeByHand(Self.settingsBase(), to: file)
        let result = try store.applySettings(change)
        #expect(result.configuration == Self.changed(Self.settingsBase()) { $0.refreshIntervalSeconds = 600 })
        #expect(result.conflicts.isEmpty)
        #expect(!store.state.isPlaceholder)
    }

    /// Missing after a valid read: starts from the last valid configuration
    /// and writes the file again.
    @Test func aDeletedFileIsWrittenAgain() throws {
        let base = Self.settingsBase()
        let (store, file, dir) = try loadedStore("apply-deleted", base)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.removeItem(at: file)
        #expect(store.load().1 != nil)
        let window = Self.changed(base) { $0.refreshIntervalSeconds = 600 }
        #expect(try store.applySettings(SettingsChange(base: base, window: window)).written)
        #expect(try onDisk(file) == window)
        #expect(store.load().1 == nil)
    }

    /// The default could not be written at first launch: a change tries
    /// again, since there is no user file to protect.
    @Test func aDefaultThatCouldNotBeWrittenIsWrittenWithTheChange() throws {
        let dir = try makeTempDirectory("apply-unwritten")
        defer { try? FileManager.default.removeItem(at: dir) }
        let blocker = dir.appendingPathComponent("blocker")
        try Data().write(to: blocker)
        let file = blocker.appendingPathComponent("config.json")
        let store = ConfigStore(fileURL: file)
        #expect(store.load().1 != nil)
        #expect(!store.state.isPlaceholder)
        let change = SettingsChange(base: store.current, window: Self.changed(store.current) { $0.refreshIntervalSeconds = 600 })
        #expect(throws: (any Error).self) { try store.applySettings(change) }

        try FileManager.default.removeItem(at: blocker)
        #expect(try store.applySettings(change).written)
        #expect(try onDisk(file).refreshIntervalSeconds == 600)
    }

    @Test func beforeAnyLoadAMissingFileIsCreatedFirst() throws {
        let dir = try makeTempDirectory("apply-unloaded")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let store = ConfigStore(fileURL: file, makeDefault: { ConfigStore.makeDefault(hasDefaultCredentials: true) })
        let result = try store.applySettings(SettingsChange(base: Configuration(), window: Configuration(refreshIntervalSeconds: 600)))
        #expect(result.configuration.accounts.count == 1)
        #expect(try onDisk(file) == result.configuration)
        #expect(result.configuration.refreshIntervalSeconds == 600)
    }

    /// US1 scenario 8: Undo reverts the Settings change and keeps the hand
    /// edit; a setting changed by hand since is named instead.
    @Test func undoKeepsALaterHandEdit() throws {
        let base = Self.settingsBase()
        let (store, file, dir) = try loadedStore("apply-undo", base)
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = try store.applySettings(SettingsChange(base: base, window: Self.changed(base) {
            $0.refreshIntervalSeconds = 600
            $0.levelColor = .pill
        }))
        let step = UndoStep(before: first.before, after: first.configuration)
        try writeByHand(Self.changed(first.configuration) {
            $0.displayDirection = .remaining
            $0.levelColor = .off
        }, to: file)

        let result = try store.applySettings(SettingsChange(undos: [step], base: base, window: base))
        #expect(result.notReverted == ["levelColor"])
        #expect(result.conflicts.isEmpty)
        #expect(result.before == result.configuration)
        let saved = try onDisk(file)
        #expect(saved.refreshIntervalSeconds == 300)
        #expect(saved.displayDirection == .remaining)
        #expect(saved.levelColor == .off)
    }

    // MARK: Reload note (spec 050 FR-017)

    private static let reloaded = "configuration reloaded: 3 account(s), 2 group(s)"

    /// US3 scenario 2: whoever reads the hand edit first hands the line out
    /// once.
    @Test(arguments: ["refresh", "settings", "headline"])
    func aHandEditIsNotedOnceByWhoeverReadsIt(reader: String) throws {
        let base = Self.settingsBase()
        let (store, file, dir) = try loadedStore("reload-\(reader)", base)
        defer { try? FileManager.default.removeItem(at: dir) }
        try writeByHand(Self.changed(base) { $0.levelColor = .pill }, to: file)
        switch reader {
        case "refresh": _ = store.load()
        case "settings": _ = try store.applySettings(SettingsChange(base: base, window: Self.changed(base) { $0.refreshIntervalSeconds = 600 }))
        default: _ = try store.update { $0.settingHeadline(.claude(.fiveHour), accountId: "max") }
        }
        #expect(store.takeLoadNotes() == [Self.reloaded])
        _ = store.load()
        _ = try store.update { $0 }
        #expect(store.takeLoadNotes().isEmpty)
    }

    /// The first load and the store's own writes are no reloads, and
    /// neither is an edit that changes nothing in effect.
    @Test func otherReadsAreNotNoted() throws {
        let base = Self.settingsBase()
        let dir = try makeTempDirectory("reload-none")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        try writeByHand(base, to: file)
        let store = ConfigStore(fileURL: file)
        _ = store.load()
        #expect(store.takeLoadNotes().isEmpty)
        _ = try store.applySettings(SettingsChange(base: base, window: Self.changed(base) { $0.refreshIntervalSeconds = 600 }))
        _ = store.load()
        #expect(store.takeLoadNotes().isEmpty)

        // The same settings in another format and with an unknown key.
        let object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        try JSONSerialization.data(withJSONObject: object.merging(["comment": "mine"]) { $1 }).write(to: file)
        try bumpModificationDate(file, by: 20)
        #expect(store.load().1 == nil)
        #expect(store.takeLoadNotes().isEmpty)
    }

    /// The first valid read after a broken file is a reload, also with the
    /// same content and at launch; after a deleted one it is not.
    @Test func theFirstValidReadAfterABrokenFileIsNoted() throws {
        let base = Self.settingsBase()
        let (store, file, dir) = try loadedStore("reload-broken", base)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("{ broken".utf8).write(to: file)
        _ = store.load()
        try writeByHand(base, to: file)
        _ = store.load()
        #expect(store.takeLoadNotes() == [Self.reloaded])

        try FileManager.default.removeItem(at: file)
        _ = store.load()
        try writeByHand(base, to: file)
        #expect(store.load().1 == nil)
        #expect(store.takeLoadNotes().isEmpty)

        try Data("{ broken".utf8).write(to: file)
        let launched = ConfigStore(fileURL: file)
        _ = launched.load()
        try writeByHand(base, to: file)
        _ = launched.load()
        #expect(launched.takeLoadNotes() == [Self.reloaded])
    }

    /// A second read before the notes are taken does not lose the line.
    @Test func theReloadLineSurvivesALaterRead() throws {
        let base = Self.settingsBase()
        let (store, file, dir) = try loadedStore("reload-kept", base)
        defer { try? FileManager.default.removeItem(at: dir) }
        try writeByHand(Self.changed(base) { $0.levelColor = .pill }, to: file)
        _ = store.load()
        try bumpModificationDate(file)
        _ = store.load()
        #expect(store.takeLoadNotes() == [Self.reloaded])
    }

    // MARK: Checks for saving

    /// The combination is not valid: the hand edit removed the group the
    /// Settings change adds an account to.
    @Test func anInvalidCombinationWritesNothing() throws {
        let base = Self.settingsBase()
        let (store, file, dir) = try loadedStore("apply-invalid", base)
        defer { try? FileManager.default.removeItem(at: dir) }
        try writeByHand(Self.changed(base) { $0.groups.remove(at: 1) }, to: file)
        let bytes = try Data(contentsOf: file)
        let window = Self.changed(base) {
            $0.accounts.append(Account(id: "new", displayName: "New", kind: .tokenBased(TokenBasedSettings(groupId: "h"))))
        }
        let error = #expect(throws: ConfigurationError.self) { try store.applySettings(SettingsChange(base: base, window: window)) }
        #expect(error?.kind == .unknownGroup)
        #expect(try Data(contentsOf: file) == bytes)
        #expect(store.current.groups.count == 1)
    }

    /// Spec 038 FR-008: a file with an invalid pattern loads, but blocks
    /// every save from Settings until it is corrected.
    @Test func anInvalidPatternInTheFileBlocksASave() throws {
        let dir = try makeTempDirectory("apply-pattern")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        try Data(SessionKindStorageTests.json(
            #""sessionKind": "otherProvider", "condition": { "field": "model", "operator": "regex", "text": "^gateway-(a" }"#).utf8).write(to: file)
        let bytes = try Data(contentsOf: file)
        let store = ConfigStore(fileURL: file)
        let base = store.load().0
        #expect(throws: ConfigurationError(kind: .condition, message: #"Account "Lab gateway": the regular expression is not valid"#)) {
            try store.applySettings(SettingsChange(base: base, window: Self.changed(base) { $0.refreshIntervalSeconds = 600 }))
        }
        #expect(try Data(contentsOf: file) == bytes)
    }

    /// Input that decoding would drop is refused with today's messages, not
    /// lost silently (research R1).
    @Test func refusedInputThrowsAndLeavesTheFile() throws {
        let base = Self.settingsBase()
        let (store, file, dir) = try loadedStore("apply-refused", base)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bytes = try Data(contentsOf: file)
        let inputs: [(ConfigurationError.Kind, String, (inout Configuration) -> Void)] = [
            (.sessionDirectoryEntry, #"OpenCode data directory "lab/*/opencode""#, { $0.openCodeDirectories = ["lab/*/opencode"] }),
            (.sessionDirectoryEntry, #"Additional session directory "~/*/claude" of account "Max""#, { $0.accounts[0].kind.additionalSessionDirectories = ["~/*/claude"] }),
            (.condition, #"Account "Member one": the condition needs a text"#, {
                $0.accounts[1].kind = .tokenBased(TokenBasedSettings(groupId: "g", sessionKind: .claudeCodeVertex,
                                                                     condition: MatchCondition(field: .model, operator: .contains, text: " ")))
            }),
        ]
        for (kind, message, edit) in inputs {
            let error = #expect(throws: ConfigurationError.self) { try store.applySettings(SettingsChange(base: base, window: Self.changed(base, edit))) }
            #expect(error?.kind == kind)
            #expect(error?.message.hasPrefix(message) == true)
            #expect(try Data(contentsOf: file) == bytes)
        }
    }

    /// Spec 034 FR-006a: two accounts on the default directory do not block
    /// a save when the file has them or an undo restores them, but a
    /// Settings change may not create them.
    @Test func aSharedDefaultDirectoryIsOnlyRefusedWhenItIsNew() throws {
        var shared = Self.settingsBase()
        shared.accounts = [
            Account(id: "one", displayName: "One", kind: .subscription(SubscriptionSettings(credentialDirectory: "~/.claude"))),
            Account(id: "two", displayName: "Two", kind: .subscription(SubscriptionSettings(credentialDirectory: ""))),
        ]
        let (store, file, dir) = try loadedStore("apply-shared", shared)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(try store.applySettings(SettingsChange(base: shared, window: Self.changed(shared) { $0.refreshIntervalSeconds = 600 })).written)

        let current = store.current
        let fixed = try store.applySettings(SettingsChange(base: current, window: Self.changed(current) {
            $0.accounts[1].kind = .subscription(SubscriptionSettings(credentialDirectory: "~/.other"))
        }))
        let bytes = try Data(contentsOf: file)
        let error = #expect(throws: ConfigurationError.self) {
            try store.applySettings(SettingsChange(base: fixed.configuration, window: Self.changed(fixed.configuration) {
                $0.accounts[1].kind = .subscription(SubscriptionSettings(credentialDirectory: ""))
            }))
        }
        #expect(error?.kind == .duplicateCredentialDirectory)
        #expect(try Data(contentsOf: file) == bytes)

        let undo = SettingsChange(undos: [UndoStep(before: fixed.before, after: fixed.configuration)], base: fixed.before, window: fixed.before)
        #expect(try store.applySettings(undo).configuration == fixed.before)
    }

    // MARK: Nothing to write

    @Test func anUnchangedResultWritesNothing() throws {
        let base = Self.settingsBase()
        let (store, file, dir) = try loadedStore("apply-same", base)
        defer { try? FileManager.default.removeItem(at: dir) }
        let window = Self.changed(base) { $0.refreshIntervalSeconds = 600 }
        // The hand edit already holds the change, in another format.
        try writeByHand(window, to: file)
        let bytes = try Data(contentsOf: file)
        let result = try store.applySettings(SettingsChange(base: base, window: window))
        #expect(!result.written)
        #expect(result.configuration == window)
        #expect(result.before == window)
        #expect(try Data(contentsOf: file) == bytes)
    }

    /// Research R1, SC-008: the condition a Directory only account keeps in
    /// memory survives a hand edit that changes nothing in effect, is no
    /// conflict, and is back after an undo.
    @Test func aConditionKeptInMemorySurvivesAFormattingOnlyEdit() throws {
        let base = Self.settingsBase()
        let (store, file, dir) = try loadedStore("apply-memory", base)
        defer { try? FileManager.default.removeItem(at: dir) }
        let kept = Self.changed(base) {
            $0.accounts[1].kind = .tokenBased(TokenBasedSettings(groupId: "g", sessionKind: .claudeCodeDirectoryOnly,
                                                                 condition: MatchCondition(field: .model, operator: .contains, text: "glm")))
        }
        #expect(try store.applySettings(SettingsChange(base: base, window: kept)).configuration == kept)

        try writeByHand(kept, to: file)
        #expect(store.load().0 == kept)
        // Another entry edited by hand does not lose it either.
        try writeByHand(Self.changed(kept) { $0.accounts[0].displayName = "By hand" }, to: file)

        let removed = Self.changed(kept) { $0.accounts.remove(at: 1) }
        let result = try store.applySettings(SettingsChange(base: kept, window: removed))
        #expect(result.conflicts.isEmpty)
        #expect(result.before == Self.changed(kept) { $0.accounts[0].displayName = "By hand" })

        let undone = try store.applySettings(SettingsChange(undos: [UndoStep(before: result.before, after: result.configuration)],
                                                            base: result.before, window: result.before))
        #expect(undone.configuration == result.before)
        #expect(undone.notReverted.isEmpty)
    }

    private func bumpModificationDate(_ file: URL, by seconds: TimeInterval = 2) throws {
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        let mtime = attrs[.modificationDate] as! Date
        try FileManager.default.setAttributes([.modificationDate: mtime.addingTimeInterval(seconds)], ofItemAtPath: file.path)
    }
}
