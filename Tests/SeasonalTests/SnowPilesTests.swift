import CoreGraphics
import Foundation
import Testing
@testable import Seasonal

/// The piles' lifetime of spec 049 FR-007, FR-008, FR-015 and FR-021.
@Suite struct SnowPilesTests {
    let calendar = SeasonCalendarTests.calendar("Europe/Berlin")

    @Test func pilesSurviveTheDayAndClearOnTheNext() {
        let id = UUID()
        var piles = SnowPiles()
        piles.startDay(of: SeasonCalendarTests.date(2026, 12, 27, hour: 9, in: calendar), calendar: calendar)
        piles.heights[id] = [1, 2, 3]
        piles.startDay(of: SeasonCalendarTests.date(2026, 12, 27, hour: 23, in: calendar), calendar: calendar)
        #expect(piles.heights[id] == [1, 2, 3])
        piles.startDay(of: SeasonCalendarTests.date(2026, 12, 28, hour: 0, in: calendar), calendar: calendar)
        #expect(piles.heights.isEmpty)
    }

    @Test func pilesOfVanishedCatchersAreDropped() {
        var rng = SeededGenerator(seed: 12)
        let kept = UUID(), gone = UUID()
        var field = SnowField(size: SnowFieldTests.size, spawns: false)
        field.piles.heights[kept] = Array(repeating: 1, count: 360)
        field.piles.heights[gone] = Array(repeating: 1, count: 360)
        field.step(dt: 0.1, catchers: [SnowFieldTests.catcher(kept)], using: &rng)
        #expect(field.piles.heights[kept] != nil)
        #expect(field.piles.heights[gone] == nil)
    }

    /// FR-021: a static even layer of min(2, clearance), no flakes.
    @Test func reduceMotionShowsAStaticLayer() {
        #expect(SnowPiles.staticHeight(clearance: 10) == 2)
        #expect(SnowPiles.staticHeight(clearance: 1.5) == 1.5)
        #expect(SnowPiles.staticHeight(clearance: 0) == 0)
        #expect(SnowPiles.staticLayer(width: 20, clearance: 3) == Array(repeating: 2, count: 20))
        #expect(SnowPiles.staticLayer(width: 19.5, clearance: 1) == Array(repeating: 1, count: 20))
    }

    /// FR-021: under Reduce Motion the scene lets no flake fall.
    @MainActor
    @Test func reduceMotionLetsNoFlakeFall() {
        let scene = SeasonalScene()
        scene.begin(effect: .snow, reducedMotion: true, now: Date(), calendar: calendar)
        scene.advance(to: Date(), size: SnowFieldTests.size)
        scene.advance(to: Date().addingTimeInterval(0.05), size: SnowFieldTests.size)
        #expect(scene.field.flakes.isEmpty)
        scene.begin(effect: .snow, reducedMotion: false, now: Date(), calendar: calendar)
        scene.advance(to: Date(), size: SnowFieldTests.size)
        #expect(!scene.field.flakes.isEmpty)
    }

    /// FR-021: under Reduce Motion a catcher draws the static layer, not
    /// the day's piles, which stay in memory; without it, the piles.
    @MainActor
    @Test func reduceMotionPileHeightsAreTheStaticLayer() {
        let id = UUID()
        let controller = SeasonalController(greetingStore: InMemoryGreetingYearStore(),
                                            previewSource: InMemoryPreviewSource(preview: .snow),
                                            calendar: calendar, log: { _ in })
        let now = SeasonCalendarTests.date(2026, 7, 1, in: calendar)
        // An earlier opening the same day leaves a pile.
        controller.opened(now: now, enabled: true, isDemoBuild: false, reduceMotion: false)
        controller.scene.field.piles.heights[id] = Array(repeating: 4, count: 40)
        #expect(controller.pileHeights(for: id, width: 40, clearance: 10) == Array(repeating: 4, count: 40))
        controller.closed()
        controller.opened(now: now.addingTimeInterval(60), enabled: true, isDemoBuild: false, reduceMotion: true)
        #expect(controller.pileHeights(for: id, width: 40, clearance: 10) == Array(repeating: 2, count: 40))
        #expect(controller.pileHeights(for: UUID(), width: 10, clearance: 1) == Array(repeating: 1, count: 10))
        #expect(controller.scene.field.piles.heights[id]?.first == 4)
    }

    /// FR-008: a catcher whose frame briefly has no width keeps its pile.
    @Test func zeroWidthFrameKeepsThePile() {
        var rng = SeededGenerator(seed: 14)
        let id = UUID()
        var field = SnowField(size: SnowFieldTests.size, spawns: false)
        field.piles.heights[id] = Array(repeating: 1, count: 360)
        field.step(dt: 0.1, catchers: [SnowFieldTests.catcher(id, minX: 0, maxX: 0)], using: &rng)
        #expect(field.piles.heights[id]?.count == 360)
    }

    /// FR-015: the toggle going off keeps the piles in memory while nothing
    /// is drawn.
    @MainActor
    @Test func toggleOffKeepsThePiles() {
        let id = UUID()
        let controller = SeasonalController(greetingStore: InMemoryGreetingYearStore(),
                                            previewSource: InMemoryPreviewSource(preview: .snow),
                                            calendar: calendar, log: { _ in })
        controller.opened(now: SeasonCalendarTests.date(2026, 7, 1, in: calendar), enabled: true,
                          isDemoBuild: false, reduceMotion: false)
        controller.scene.field.piles.heights[id] = [1, 1]
        controller.setEnabled(false)
        #expect(controller.effect == .none)
        #expect(controller.pileHeights(for: id, width: 2, clearance: 10) == [1, 1])
    }
}
