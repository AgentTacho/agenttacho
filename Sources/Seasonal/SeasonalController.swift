import CoreGraphics
import Foundation
import Observation

/// The seasonal state of the dropdown (spec 049 plan D4a). The observed
/// values change only when the dropdown opens or closes and when the toggle
/// changes, so the 30 fps simulation, which lives in the unobserved `scene`,
/// never re-renders the dropdown (FR-019, FR-020).
@MainActor
@Observable
final class SeasonalController {
    /// The app's instance: the stores in the app's own defaults and the
    /// Mac's local calendar (spec 049 FR-001, FR-012, FR-016).
    static let shared = SeasonalController(greetingStore: UserDefaultsGreetingYearStore(),
                                                  previewSource: UserDefaultsPreviewSource(),
                                                  calendar: .autoupdatingCurrent,
                                                  log: { _ in })

    /// The effect of the current opening, none while closed (spec 049 FR-002,
    /// FR-015).
    private(set) var effect: Season = .none
    /// True while the New Year greeting row is shown; it stays until close
    /// when the toggle goes off, so the dropdown does not resize (spec 049
    /// FR-011, FR-015, FR-022).
    private(set) var showsGreetingRow = false
    /// The year the greeting names (spec 049 FR-011).
    private(set) var greetingYear = 0
    /// True while something moves and the timelines must tick (spec 049
    /// FR-020, FR-021).
    private(set) var running = false
    /// True when Reduce Motion was on at the opening (spec 049 FR-021).
    private(set) var reducedMotion = false
    /// The time the current opening started, for the fireworks and the
    /// greeting fade (spec 049 FR-011).
    private(set) var openedAt: Date?
    /// Where the greeting text stands in the current opening (spec 049
    /// FR-011, FR-021).
    private(set) var greetingPhase: GreetingPhase = .hidden

    /// The simulation state (spec 049 plan D4a): snow field, piles, catcher
    /// geometry, Santa flight and fireworks. Not observed.
    @ObservationIgnored let scene = SeasonalScene()
    /// Receives one diagnostics line per relevant opening (spec 049 FR-024).
    @ObservationIgnored var log: (String) -> Void

    @ObservationIgnored private let greetingStore: GreetingYearStore
    @ObservationIgnored private let previewSource: PreviewSource
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private var isOpen = false
    /// Ends the fireworks' timeline after the show and the fade (spec 049
    /// FR-011); cancelled on close (FR-020).
    @ObservationIgnored private var showTask: Task<Void, Never>?
    /// Counts the openings and the toggle going off, so a greeting task
    /// whose sleep ended just before it was cancelled cannot change a later
    /// state (spec 049 FR-015, FR-020).
    @ObservationIgnored private var generation = 0
    /// Waits the given seconds; injected by tests (spec 049 FR-011).
    @ObservationIgnored private let sleep: @Sendable (Double) async throws -> Void

    init(greetingStore: GreetingYearStore, previewSource: PreviewSource, calendar: Calendar,
         log: @escaping (String) -> Void,
         sleep: @escaping @Sendable (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.greetingStore = greetingStore
        self.previewSource = previewSource
        self.calendar = calendar
        self.log = log
        self.sleep = sleep
    }

    /// The dropdown opened: takes the opening's one decision (spec 049
    /// FR-002), stores the greeting year when the row is shown (FR-012),
    /// clears the piles of an earlier day (FR-007) and logs (FR-024). A
    /// second call before `closed()` belongs to the same opening and is
    /// ignored.
    func opened(now: Date, enabled: Bool, isDemoBuild: Bool, reduceMotion: Bool) {
        guard !isOpen else { return }
        isOpen = true
        generation += 1
        let decision = SeasonDecision.decide(date: now, calendar: calendar, enabled: enabled,
                                             preview: previewSource.preview, isDemoBuild: isDemoBuild,
                                             greetedYear: greetingStore.greetedYear, reduceMotion: reduceMotion)
        if let year = decision.storeGreetingYear {
            greetingStore.greetedYear = year
        }
        scene.begin(effect: decision.effect, reducedMotion: decision.reducedMotion, now: now, calendar: calendar)
        effect = decision.effect
        reducedMotion = decision.reducedMotion
        greetingYear = decision.greetingYear
        showsGreetingRow = decision.effect == .newYear
        openedAt = now
        running = decision.effect != .none && !decision.reducedMotion
        greetingPhase = decision.effect == .newYear && decision.reducedMotion ? .shown : .hidden
        if decision.effect == .newYear, !decision.reducedMotion {
            scheduleGreeting()
        }
        if let message = decision.logMessage {
            log(message)
        }
    }

    /// The greeting fades in at 3 s while the fireworks go on; once the
    /// 10 s show ends nothing moves any more, so the timelines pause (spec 049
    /// FR-011, FR-020).
    private func scheduleGreeting() {
        let current = generation
        let sleep = sleep
        showTask = Task { [weak self] in
            do { try await sleep(FireworksShow.greetingStart) } catch { return }
            guard let self, self.generation == current else { return }
            self.greetingPhase = .fading
            do { try await sleep(FireworksShow.fade + 0.1) } catch { return }
            guard self.generation == current else { return }
            self.greetingPhase = .shown
            let rest = FireworksShow.duration - FireworksShow.greetingStart - FireworksShow.fade - 0.1
            do { try await sleep(rest) } catch { return }
            guard self.generation == current else { return }
            self.running = false
        }
    }

    /// The dropdown closed: every animation stops and the opening's flakes,
    /// flight and fireworks are dropped; the piles stay in memory (spec 049
    /// FR-020, US3 scenario 3).
    func closed() {
        isOpen = false
        generation += 1
        showTask?.cancel()
        showTask = nil
        greetingPhase = .hidden
        scene.end()
        running = false
        effect = .none
        showsGreetingRow = false
        openedAt = nil
    }

    /// The toggle changed. Off clears a running effect at once while the
    /// greeting row keeps its height until close; on waits for the next
    /// opening (spec 049 FR-015, edge case "toggle turned back on").
    func setEnabled(_ enabled: Bool) {
        guard !enabled, effect != .none else { return }
        generation += 1
        showTask?.cancel()
        showTask = nil
        // The row stays, empty, until close (FR-015).
        greetingPhase = .hidden
        scene.end()
        effect = .none
        running = false
    }

    /// The greeting task of the current opening, for tests (spec 049
    /// FR-011).
    var greetingTask: Task<Void, Never>? { showTask }

    /// The heights a snow catcher `width` points wide draws, one value per
    /// 1 pt column: its pile, or an empty array when it has none (spec 049
    /// FR-005, FR-008); under Reduce Motion in the snow season the static
    /// even layer instead (FR-021).
    func pileHeights(for id: UUID, width: CGFloat, clearance: CGFloat) -> [Float] {
        if reducedMotion, effect.hasSnow {
            return SnowPiles.staticLayer(width: width, clearance: clearance)
        }
        return scene.field.piles.heights[id] ?? []
    }
}

/// The greeting text's state in one opening (spec 049 FR-011, FR-021):
/// hidden during the fireworks, fading in for 0.6 s, then shown; shown at
/// once under Reduce Motion.
enum GreetingPhase: Sendable, Equatable {
    case hidden
    case fading
    case shown
}

/// The unobserved simulation state of the dropdown's seasonal effects (spec
/// 049 plan D4a). The overlay steps it from its `Canvas` closure, the snow
/// catchers write their geometry into it and read their piles from it;
/// none of that triggers a view update.
@MainActor
final class SeasonalScene {
    /// What a snow catcher reports about itself besides its frame (spec 049
    /// FR-005, plan D2).
    struct CatcherMark: Equatable, Sendable {
        var clearance: CGFloat
        /// True for a catcher inside the sections' scroll view.
        var insideViewport: Bool
        /// False for an inert catcher, which takes no snow.
        var isActive = true
    }

    /// The snow simulation with the piles, which outlive an opening (spec
    /// 049 FR-007).
    var field = SnowField(size: .zero)
    /// The marks of the catchers in the view tree, keyed by catcher id
    /// (spec 049 FR-008).
    var marks: [UUID: CatcherMark] = [:]
    /// The catchers' frames in the panel's coordinate space.
    var frames: [UUID: CGRect] = [:]
    /// The visible frame of the sections' scroll view, nil while unknown.
    var viewport: CGRect?
    private(set) var effect: Season = .none
    private(set) var reducedMotion = false
    /// The New Year show, planned at the first frame once the panel's size
    /// is known (spec 049 FR-011).
    private(set) var fireworks: FireworksShow?
    /// The opening's one sleigh flight on the Santa days, nil otherwise and
    /// under Reduce Motion (spec 049 FR-009, FR-021).
    private(set) var flight: SantaFlight?
    private var openedAt: Date?
    private var lastStep: Date?
    private var generator = SystemRandomNumberGenerator()

    /// The smallest panel side the fireworks are planned for (spec 049
    /// FR-011).
    static let minimumShowSize: CGFloat = 60

    nonisolated init() {}

    /// An opening starts: piles of an earlier local day are cleared (spec 049
    /// FR-007) and, unless motion is reduced, flakes start falling (FR-003,
    /// FR-021).
    func begin(effect: Season, reducedMotion: Bool, now: Date, calendar: Calendar) {
        field.piles.startDay(of: now, calendar: calendar)
        field.clearFlakes()
        field.spawns = effect.hasSnow && !reducedMotion
        self.effect = effect
        self.reducedMotion = reducedMotion
        fireworks = nil
        // A new delay, height and direction for every opening (US3
        // scenario 3).
        flight = effect == .santa && !reducedMotion ? SantaFlight.plan(using: &generator) : nil
        openedAt = now
        lastStep = nil
    }

    /// The catchers in the view tree changed: the frames of catchers that
    /// left it go with their marks, so they do not pile up over weeks of rows
    /// coming and going (spec 049 FR-008). A frame that arrives before its
    /// catcher's first mark stays.
    func updateMarks(_ newMarks: [UUID: CatcherMark]) {
        for id in marks.keys where newMarks[id] == nil {
            frames[id] = nil
        }
        marks = newMarks
    }

    /// The opening ended or the toggle went off: the opening's moving parts
    /// are dropped, the piles stay (spec 049 FR-015, FR-020).
    func end() {
        field.clearFlakes()
        field.spawns = false
        effect = .none
        fireworks = nil
        flight = nil
        openedAt = nil
        lastStep = nil
    }

    /// The active catchers that report a mark and a frame, resolved against
    /// the viewport (spec 049 FR-004, FR-008).
    func catchers() -> [SnowCatcherInfo] {
        marks.compactMap { id, mark in
            guard mark.isActive else { return nil }
            return frames[id].map {
                SnowCatcherInfo.resolve(id: id, frame: $0, clearance: mark.clearance,
                                        insideViewport: mark.insideViewport, viewport: viewport)
            }
        }
    }

    /// Seconds since the opening started, nil while closed (spec 049 FR-009,
    /// FR-011).
    func elapsed(at date: Date) -> Double? {
        openedAt.map { date.timeIntervalSince($0) }
    }

    /// The fireworks' sparks at `date` (spec 049 FR-011).
    func sparks(at date: Date) -> [Spark] {
        guard let fireworks, let openedAt else { return [] }
        return fireworks.sparks(at: date.timeIntervalSince(openedAt))
    }

    /// Advances the snow to `date` for a panel of `size`; called once per
    /// frame from the overlay's `Canvas` (spec 049 plan D4a). A long gap
    /// (a stalled frame) counts as one tenth of a second.
    func advance(to date: Date, size: CGSize) {
        // Planned once the panel has its real size: on the first opening
        // after launch it can be 1 pt tall for a frame (FR-011).
        if effect == .newYear, !reducedMotion, fireworks == nil, size.width >= Self.minimumShowSize,
           size.height >= Self.minimumShowSize {
            fireworks = FireworksShow.plan(size: size, using: &generator)
        }
        guard effect.hasSnow, !reducedMotion else { return }
        let dt = lastStep.map { min(max(date.timeIntervalSince($0), 0), 0.1) } ?? 0
        lastStep = date
        field.size = size
        field.step(dt: dt, catchers: catchers(), using: &generator)
    }
}
