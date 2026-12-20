import CoreGraphics
import Foundation
import Testing
@testable import Seasonal

/// The per-opening lifecycle of spec 049 FR-002, FR-012, FR-015, FR-020 and
/// SC-006.
@MainActor
@Suite struct SeasonalControllerTests {
    let calendar = SeasonCalendarTests.calendar("Europe/Berlin")

    func date(_ month: Int, _ day: Int, hour: Int = 12) -> Date {
        SeasonCalendarTests.date(month == 1 ? 2027 : 2026, month, day, hour: hour, in: calendar)
    }

    func controller(store: InMemoryGreetingYearStore = InMemoryGreetingYearStore(),
                    preview: InMemoryPreviewSource = InMemoryPreviewSource(),
                    log: @escaping (String) -> Void = { _ in },
                    sleep: @escaping @Sendable (Double) async throws -> Void = { _ in }) -> SeasonalController {
        SeasonalController(greetingStore: store, previewSource: preview, calendar: calendar, log: log, sleep: sleep)
    }

    /// An immediate sleep that records the greeting phase and the seconds
    /// of every wait; it returns normally even when the task was cancelled,
    /// like a sleep that ended just before the cancel.
    @MainActor final class SleepRecorder {
        weak var controller: SeasonalController?
        var waits: [(seconds: Double, phase: GreetingPhase?)] = []

        func sleep(_ seconds: Double) {
            waits.append((seconds, controller?.greetingPhase))
        }
    }

    func recordingController(preview: InMemoryPreviewSource) -> (SeasonalController, SleepRecorder) {
        let recorder = SleepRecorder()
        let controller = controller(preview: preview, sleep: { seconds in await recorder.sleep(seconds) })
        recorder.controller = controller
        return (controller, recorder)
    }

    @Test func oneDecisionPerOpening() {
        let preview = InMemoryPreviewSource(preview: .snow)
        let controller = controller(preview: preview)
        controller.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
        #expect(controller.effect == .snow)
        #expect(controller.running)
        // A second notice of the same opening, or a date change, keeps it (FR-002).
        preview.preview = .newYear
        controller.opened(now: date(1, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
        #expect(controller.effect == .snow)
        #expect(!controller.showsGreetingRow)
        controller.closed()
        controller.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
        #expect(controller.effect == .newYear)
        #expect(controller.showsGreetingRow)
    }

    @Test func calendarNewYearStoresTheYearAtOpening() {
        let store = InMemoryGreetingYearStore()
        let controller = controller(store: store)
        controller.opened(now: date(1, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
        #expect(controller.effect == .newYear)
        #expect(controller.showsGreetingRow)
        #expect(controller.greetingYear == 2027)
        #expect(store.greetedYear == 2027)
        controller.closed()
        controller.opened(now: date(1, 1, hour: 18), enabled: true, isDemoBuild: false, reduceMotion: false)
        #expect(controller.effect == .none)
        #expect(!controller.showsGreetingRow)
    }

    /// SC-006: 20 openings on Jan 1 with restarts in between (a new
    /// controller sharing the store) greet exactly once.
    @Test func greetingPlaysOnceAcrossRestarts() {
        let store = InMemoryGreetingYearStore()
        var greetings = 0
        for opening in 0..<20 {
            let controller = controller(store: store)
            controller.opened(now: date(1, 1, hour: opening % 24), enabled: true, isDemoBuild: false, reduceMotion: false)
            if controller.showsGreetingRow { greetings += 1 }
            controller.closed()
        }
        #expect(greetings == 1)
    }

    /// SC-006: with the preview, all 20 openings greet and nothing is stored.
    @Test func previewGreetsEveryOpening() {
        let store = InMemoryGreetingYearStore()
        let preview = InMemoryPreviewSource(preview: .newYear)
        var greetings = 0
        for _ in 0..<20 {
            let controller = controller(store: store, preview: preview)
            controller.opened(now: date(1, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
            if controller.showsGreetingRow { greetings += 1 }
            controller.closed()
        }
        #expect(greetings == 20)
        #expect(store.greetedYear == nil)
    }

    @Test func toggleOffWhileOpenKeepsTheGreetingRow() {
        let controller = controller(preview: InMemoryPreviewSource(preview: .newYear))
        controller.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
        controller.setEnabled(false)
        #expect(controller.effect == .none)
        #expect(!controller.running)
        #expect(controller.showsGreetingRow)
        controller.closed()
        #expect(!controller.showsGreetingRow)
    }

    @Test func toggleOnWhileOpenWaitsForTheNextOpening() {
        let controller = controller(preview: InMemoryPreviewSource(preview: .snow))
        controller.opened(now: date(7, 1), enabled: false, isDemoBuild: false, reduceMotion: false)
        #expect(controller.effect == .none)
        controller.setEnabled(true)
        #expect(controller.effect == .none)
        #expect(!controller.running)
        controller.closed()
        controller.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
        #expect(controller.effect == .snow)
    }

    @Test func logReceivesTheDecisionsMessage() {
        var lines: [String] = []
        let controller = controller(log: { lines.append($0) })
        controller.opened(now: date(12, 25), enabled: true, isDemoBuild: false, reduceMotion: true)
        controller.closed()
        controller.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
        controller.closed()
        controller.opened(now: date(12, 25), enabled: false, isDemoBuild: false, reduceMotion: false)
        controller.closed()
        #expect(lines == ["effect santa (calendar), reduced motion", "effect none: seasonal animations off"])
    }

    @Test func closedStopsEverything() {
        let controller = controller(preview: InMemoryPreviewSource(preview: .santa))
        let now = date(7, 1)
        controller.opened(now: now, enabled: true, isDemoBuild: false, reduceMotion: false)
        controller.scene.advance(to: now, size: CGSize(width: 360, height: 400))
        #expect(controller.running)
        #expect(!controller.scene.field.flakes.isEmpty)
        controller.closed()
        #expect(!controller.running)
        #expect(controller.effect == .none)
        #expect(controller.scene.field.flakes.isEmpty)
        #expect(!controller.scene.field.spawns)
        #expect(controller.scene.flight == nil)
    }

    /// FR-015, US4 scenario 4: the toggle going off drops the sleigh and the
    /// falling flakes of the open dropdown.
    @Test func toggleOffDropsFlightAndFlakes() {
        let controller = controller(preview: InMemoryPreviewSource(preview: .santa))
        let now = date(7, 1)
        controller.opened(now: now, enabled: true, isDemoBuild: false, reduceMotion: false)
        controller.scene.advance(to: now, size: CGSize(width: 360, height: 400))
        #expect(controller.scene.flight != nil)
        controller.setEnabled(false)
        #expect(controller.scene.flight == nil)
        #expect(controller.scene.field.flakes.isEmpty)
        controller.scene.advance(to: now.addingTimeInterval(0.1), size: CGSize(width: 360, height: 400))
        #expect(controller.scene.field.flakes.isEmpty)
    }

    /// FR-007, US1 scenarios 5 and 6, SC-005: the piles grow over many
    /// openings of one day, never above the cap, and the first opening after
    /// local midnight starts bare.
    @Test func pilesPersistAcrossOpeningsAndResetAtMidnight() {
        let controller = controller(preview: InMemoryPreviewSource(preview: .snow))
        let id = UUID()
        let size = CGSize(width: 360, height: 400)
        controller.scene.marks[id] = .init(clearance: 10, insideViewport: false)
        controller.scene.frames[id] = CGRect(x: 0, y: 200, width: 360, height: 20)
        var previous: Float = 0
        for hour in 8...23 {
            let now = date(12, 27, hour: hour)
            controller.opened(now: now, enabled: true, isDemoBuild: false, reduceMotion: false)
            controller.scene.advance(to: now, size: size)
            controller.scene.field.flakes += (0..<40).map {
                SnowFieldTests.flake(x: CGFloat($0 * 9) + 4, y: 196)
            }
            controller.scene.advance(to: now.addingTimeInterval(0.1), size: size)
            controller.closed()
            let pile = controller.scene.field.piles.heights[id] ?? []
            #expect(pile.allSatisfy { $0 <= SnowPiles.cap + 0.0001 })
            let total = pile.reduce(0, +)
            #expect(total >= previous)
            previous = total
        }
        #expect(previous > 0)
        controller.opened(now: SeasonCalendarTests.date(2026, 12, 28, hour: 0, in: calendar), enabled: true,
                          isDemoBuild: false, reduceMotion: false)
        #expect(controller.scene.field.piles.heights.isEmpty)
    }

    /// FR-011, FR-020: the greeting fades in at 3 s while the fireworks go
    /// on; once the show ends nothing runs any more.
    @Test func greetingFadesInAfterTheShowAndStopsRunning() async throws {
        let (controller, recorder) = recordingController(preview: InMemoryPreviewSource(preview: .newYear))
        controller.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
        #expect(controller.greetingPhase == .hidden)
        #expect(controller.running)
        let task = try #require(controller.greetingTask)
        await task.value
        // Hidden for 3 s, fading during the fade, then shown until the
        // 10 s show ends.
        let rest = FireworksShow.duration - FireworksShow.greetingStart - FireworksShow.fade - 0.1
        #expect(recorder.waits.map(\.seconds) == [FireworksShow.greetingStart, FireworksShow.fade + 0.1, rest])
        #expect(recorder.waits.map(\.phase) == [.hidden, .fading, .shown])
        #expect(controller.greetingPhase == .shown)
        #expect(!controller.running)
    }

    /// FR-015, FR-020: a greeting task whose wait ended just before the
    /// toggle went off or the dropdown closed changes nothing.
    @Test func toggleOffOrCloseStopsThePendingGreeting() async throws {
        let preview = InMemoryPreviewSource(preview: .newYear)
        let (toggled, toggledWaits) = recordingController(preview: preview)
        toggled.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
        let toggledTask = try #require(toggled.greetingTask)
        toggled.setEnabled(false)
        await toggledTask.value
        #expect(toggledWaits.waits.count == 1)
        #expect(toggled.greetingPhase == .hidden)
        #expect(!toggled.running)
        #expect(toggled.showsGreetingRow)

        let (closed, closedWaits) = recordingController(preview: preview)
        closed.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
        let closedTask = try #require(closed.greetingTask)
        closed.closed()
        // A new opening right away: the old task must not touch it.
        closed.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
        let reopenedTask = try #require(closed.greetingTask)
        await closedTask.value
        await reopenedTask.value
        // The old task stops after its first wait; the reopened one runs its
        // three (greeting start, fade, rest of the show).
        #expect(closedWaits.waits.count == 4)
        #expect(closed.greetingPhase == .shown)
        #expect(!closed.running)
    }

    /// FR-008: a catcher that leaves the view tree takes its frame along;
    /// the others keep theirs, inert ones included, and a frame that
    /// arrives before its catcher's first mark stays. Inert catchers take no
    /// snow.
    @Test func framesLeaveWithTheirCatchers() {
        let scene = controller(preview: InMemoryPreviewSource(preview: .snow)).scene
        let kept = UUID(), inert = UUID(), gone = UUID(), early = UUID()
        let marked = CatcherMarks(kept: kept, inert: inert)
        scene.updateMarks(marked.with(gone))
        for id in [kept, inert, gone, early] {
            scene.frames[id] = CGRect(x: 0, y: 100, width: 40, height: 10)
        }
        #expect(Set(scene.catchers().map(\.id)) == [kept, gone])
        scene.updateMarks(marked.marks)
        #expect(Set(scene.frames.keys) == [kept, inert, early])
        #expect(scene.catchers().map(\.id) == [kept])
    }

    /// The marks of one active and one inert catcher, for the frame tests.
    struct CatcherMarks {
        let marks: [UUID: SeasonalScene.CatcherMark]

        init(kept: UUID, inert: UUID) {
            marks = [kept: .init(clearance: 10, insideViewport: false),
                     inert: .init(clearance: 10, insideViewport: false, isActive: false)]
        }

        func with(_ id: UUID) -> [UUID: SeasonalScene.CatcherMark] {
            marks.merging([id: .init(clearance: 10, insideViewport: false)]) { $1 }
        }
    }

    /// FR-012: a greeting shown without motion counts as played.
    @Test func reducedMotionGreetingCountsAsPlayed() {
        let store = InMemoryGreetingYearStore()
        let controller = controller(store: store)
        controller.opened(now: date(1, 1), enabled: true, isDemoBuild: false, reduceMotion: true)
        #expect(controller.showsGreetingRow)
        #expect(controller.greetingPhase == .shown)
        #expect(store.greetedYear == 2027)
        controller.closed()
        controller.opened(now: date(1, 1, hour: 15), enabled: true, isDemoBuild: false, reduceMotion: true)
        #expect(!controller.showsGreetingRow)
    }

    /// US4 scenario 3: with the toggle off on Jan 1 nothing is stored, so
    /// turning it on again later that day still greets once.
    @Test func greetingAfterToggleBackOnPlaysOnce() {
        let store = InMemoryGreetingYearStore()
        let controller = controller(store: store)
        controller.opened(now: date(1, 1, hour: 9), enabled: false, isDemoBuild: false, reduceMotion: false)
        #expect(!controller.showsGreetingRow)
        #expect(store.greetedYear == nil)
        controller.closed()
        controller.opened(now: date(1, 1, hour: 10), enabled: true, isDemoBuild: false, reduceMotion: false)
        #expect(controller.showsGreetingRow)
        #expect(store.greetedYear == 2027)
        controller.closed()
        controller.opened(now: date(1, 1, hour: 11), enabled: true, isDemoBuild: false, reduceMotion: false)
        #expect(!controller.showsGreetingRow)
    }

    @Test func reducedMotionIsCarried() {
        let controller = controller(preview: InMemoryPreviewSource(preview: .snow))
        controller.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: true)
        #expect(controller.effect == .snow)
        #expect(controller.reducedMotion)
        // Nothing moves, so nothing runs (FR-021).
        #expect(!controller.running)
    }

    /// FR-011, FR-021: the greeting text waits for the fireworks, or shows
    /// at once under Reduce Motion; the toggle off empties the row.
    @Test func greetingPhase() {
        let preview = InMemoryPreviewSource(preview: .newYear)
        let moving = controller(preview: preview)
        moving.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
        #expect(moving.greetingPhase == .hidden)
        #expect(moving.running)
        moving.setEnabled(false)
        #expect(moving.greetingPhase == .hidden)
        #expect(moving.showsGreetingRow)
        moving.closed()

        let calm = controller(preview: preview)
        calm.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: true)
        #expect(calm.greetingPhase == .shown)
        #expect(!calm.running)
        calm.closed()
        #expect(calm.greetingPhase == .hidden)
    }

    /// FR-011: the year in a December preview is the coming one.
    @Test func greetingYearOfADecemberPreview() {
        let controller = controller(preview: InMemoryPreviewSource(preview: .newYear))
        controller.opened(now: date(12, 20), enabled: true, isDemoBuild: false, reduceMotion: false)
        #expect(controller.greetingYear == 2027)
    }

    /// FR-009, FR-021, US3 scenario 3: a Santa opening plans one flight
    /// unless motion is reduced, and closing discards it.
    @Test func santaOpeningPlansAFlight() {
        let preview = InMemoryPreviewSource(preview: .santa)
        let controller = controller(preview: preview)
        controller.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
        #expect(controller.scene.flight != nil)
        controller.closed()
        #expect(controller.scene.flight == nil)
        controller.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: true)
        #expect(controller.scene.flight == nil)
        controller.closed()
        preview.preview = .snow
        controller.opened(now: date(7, 1), enabled: true, isDemoBuild: false, reduceMotion: false)
        #expect(controller.scene.flight == nil)
    }
}
