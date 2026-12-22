import Foundation

/// The state of one Settings window: what its controls edit, what it
/// started from and the undone steps that are not in the file yet (spec 050
/// FR-004, FR-005, data-model.md "SettingsSession"). The view binds `draft`
/// and forwards events; every decision is here (FR-022).
public struct SettingsSession: Equatable, Sendable {
    /// What the controls edit, the only field the view writes.
    public var draft: Configuration
    /// The window's starting point: the configuration it last loaded or
    /// saved.
    private(set) var applied: Configuration
    /// The starting point is the placeholder configuration (FR-004).
    private(set) var appliedIsPlaceholder: Bool
    /// Undone steps that are not written yet, oldest first (FR-005).
    public private(set) var undos: [UndoStep] = []
    /// Conflicts found while taking over a hand edit, logged by the save
    /// that applies them (FR-004).
    private(set) var carriedConflicts: Set<String> = []

    public init(state: ConfigStore.State) {
        draft = state.configuration
        applied = state.configuration
        appliedIsPlaceholder = state.isPlaceholder
    }

    /// What the user saw before the current edit: the starting point with
    /// the waiting undos reverted.
    var shown: Configuration { ConfigurationMerge.reverting(undos, in: applied).configuration }

    /// What the window wants: the draft with the placement rules judged
    /// against the state the user last saw (spec 008 FR-004a to FR-008),
    /// never against an undone one, so Undo restores exactly the previous
    /// order (spec 008 FR-014). Groups without members are kept (spec 009
    /// FR-002), and the headline choice is not the window's (spec 027
    /// FR-010).
    var candidate: Configuration {
        draft.reconcilingArrangement(previous: shown).keepingHeadlineChoices(of: applied)
    }

    /// True when there is something to write: an edit or a waiting undo.
    var hasChanges: Bool {
        !undos.isEmpty || !ConfigurationMerge.isSame(candidate, shown)
    }

    /// Takes over the configuration the app now runs on, such as a hand
    /// edit a refresh picked up: every setting and entry the user did not
    /// change here gets the new value, the others keep the window's, and
    /// what changed on both sides is remembered for the log of the next save
    /// (FR-004). The first valid configuration after the placeholder drops
    /// the edits of its accounts and groups.
    public mutating func takeOver(_ state: ConfigStore.State) {
        guard state.configuration != applied || state.isPlaceholder != appliedIsPlaceholder else { return }
        var (base, window) = (shown, draft)
        if appliedIsPlaceholder && !state.isPlaceholder {
            (base, window) = ConfigurationMerge.droppingPlaceholder(base: base, window: window)
        }
        applied = state.configuration
        appliedIsPlaceholder = state.isPlaceholder
        let merged = ConfigurationMerge.merge(base: base, window: window, file: shown, policy: .windowWins)
        draft = merged.configuration
        carriedConflicts.formUnion(merged.conflicts)
    }

    /// Reverts one applied change. An edit that was not applied is dropped,
    /// and its conflicts with it.
    public mutating func undo(_ step: UndoStep) {
        undos.append(step)
        draft = shown
        carriedConflicts = []
    }

    /// Goes back to the starting point: the window closes, and an edit or
    /// undo that could not be applied is lost with it (spec 050, edge case
    /// "The file is broken when the Settings window closes").
    public mutating func discardEdits() {
        self = SettingsSession(state: ConfigStore.State(configuration: applied, isPlaceholder: appliedIsPlaceholder))
    }

    /// The change the store has to apply, nil when there is none. Then the
    /// draft also gives up an order that ended at the default one, which is
    /// not stored (spec 008 FR-004a), so it matches what is applied again.
    public mutating func change() -> SettingsChange? {
        let (candidate, shown) = (candidate, shown)
        guard hasChanges else {
            carriedConflicts = []
            var withoutOrder = draft
            withoutOrder.arrangement = candidate.arrangement
            if ConfigurationMerge.isSame(withoutOrder, candidate) { draft = withoutOrder }
            return nil
        }
        // A value the user changed back since is no conflict any more.
        let carried = ConfigurationMerge.stillChanged(carriedConflicts, from: shown, to: candidate)
        return SettingsChange(undos: undos, base: shown, window: candidate, baseIsPlaceholder: appliedIsPlaceholder, carriedConflicts: carried)
    }

    /// The store applied the change: its result is the new starting point.
    /// Returns the step that undoes it, nil when an undo was applied as it
    /// is, which registers no new one (spec 008 FR-014).
    public mutating func saved(_ result: SettingsResult) -> UndoStep? {
        applied = result.configuration
        appliedIsPlaceholder = false
        draft = result.configuration
        undos = []
        carriedConflicts = []
        guard !ConfigurationMerge.isSame(result.before, result.configuration) else { return nil }
        return UndoStep(before: result.before, after: result.configuration)
    }

    /// Whether a published refresh result tries a refused change again
    /// (FR-006, research R6): only while the window shows a problem, and not
    /// while an edit still waits for its delay, so half-typed input is never
    /// applied early.
    public func retriesAfterRefresh(problemShown: Bool, applyPending: Bool) -> Bool {
        problemShown && !applyPending
    }
}
