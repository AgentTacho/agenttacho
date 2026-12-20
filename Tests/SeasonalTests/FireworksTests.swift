import CoreGraphics
import Foundation
import Testing
@testable import Seasonal

/// The New Year fireworks and greeting fade of spec 049 FR-011.
@Suite struct FireworksTests {
    static let size = CGSize(width: 360, height: 480)

    @Test(arguments: UInt64(1)...UInt64(40))
    func showShape(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let show = FireworksShow.plan(size: Self.size, using: &rng)
        #expect((16...20).contains(show.bursts.count))
        for burst in show.bursts {
            #expect(burst.start >= 0 && burst.start < FireworksShow.duration)
            // Every burst is gone when the show ends.
            #expect(burst.start + burst.life <= FireworksShow.duration)
            #expect(burst.center.y >= 0 && burst.center.y <= Self.size.height * 2 / 3)
            #expect(burst.center.x >= 0 && burst.center.x <= Self.size.width)
            #expect((24...36).contains(burst.particles.count))
        }
        #expect(show.sparks(at: FireworksShow.duration).isEmpty)
    }

    /// The show lasts at least 10 s (spec 049 FR-011): sparks early, in the
    /// middle and near the end, none after it.
    @Test(arguments: UInt64(1)...UInt64(20))
    func showLastsTenSeconds(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let show = FireworksShow.plan(size: Self.size, using: &rng)
        #expect(FireworksShow.duration >= 10)
        #expect(!show.sparks(at: 0.8).isEmpty)
        #expect(!show.sparks(at: 5).isEmpty)
        #expect(show.bursts.contains { $0.start + $0.life > FireworksShow.duration - 2 })
        #expect(show.sparks(at: FireworksShow.duration).isEmpty)
        #expect(show.sparks(at: 12).isEmpty)
        #expect(show.sparks(at: 1.2).allSatisfy { $0.opacity > 0 && $0.opacity <= 1 })
    }

    /// The greeting fades in at 3 s while the fireworks go on (spec 049
    /// FR-011).
    @Test func greetingStartsWhileTheShowRuns() {
        #expect(FireworksShow.greetingStart == 3)
        #expect(FireworksShow.greetingStart + FireworksShow.fade < FireworksShow.duration)
    }

    /// Gravity pulls the sparks down over a burst's life.
    @Test func sparksFallUnderGravity() throws {
        var rng = SeededGenerator(seed: 8)
        let show = FireworksShow.plan(size: Self.size, using: &rng)
        let burst = try #require(show.bursts.first)
        let early = burst.sparks(at: burst.start + 0.1)
        let late = burst.sparks(at: burst.start + burst.life * 0.9)
        let earlyY = early.map(\.position.y).reduce(0, +) / CGFloat(early.count)
        let lateY = late.map(\.position.y).reduce(0, +) / CGFloat(late.count)
        #expect(lateY > earlyY)
    }

    @Test func greetingFade() {
        #expect(FireworksShow.greetingOpacity(at: 0) == 0)
        #expect(FireworksShow.greetingOpacity(at: 2.99) == 0)
        #expect(FireworksShow.greetingOpacity(at: 3.6) == 1)
        #expect(FireworksShow.greetingOpacity(at: 10) == 1)
        var previous = 0.0
        for step in 0...60 {
            let value = FireworksShow.greetingOpacity(at: 3.0 + Double(step) * 0.01)
            #expect(value >= previous)
            previous = value
        }
    }

    /// FR-021: under Reduce Motion the scene plans no show.
    @MainActor
    @Test func reducedMotionPlansNoShow() {
        let scene = SeasonalScene()
        let start = Date()
        scene.begin(effect: .newYear, reducedMotion: true, now: start, calendar: Calendar(identifier: .gregorian))
        scene.advance(to: start, size: Self.size)
        scene.advance(to: start.addingTimeInterval(0.5), size: Self.size)
        #expect(scene.fireworks == nil)
        #expect(scene.sparks(at: start.addingTimeInterval(1)).isEmpty)
    }

    /// US2 scenario 5: no snow falls on the New Year.
    @MainActor
    @Test func newYearLetsNoSnowFall() {
        let scene = SeasonalScene()
        let start = Date()
        scene.begin(effect: .newYear, reducedMotion: false, now: start, calendar: Calendar(identifier: .gregorian))
        scene.advance(to: start, size: Self.size)
        scene.advance(to: start.addingTimeInterval(0.05), size: Self.size)
        #expect(scene.field.flakes.isEmpty)
    }

    /// FR-011: the show waits for the panel's real size, so a 1 pt tall
    /// first frame does not squeeze every burst to the top edge.
    @MainActor
    @Test func showWaitsForTheRealPanelSize() throws {
        let scene = SeasonalScene()
        let start = Date()
        scene.begin(effect: .newYear, reducedMotion: false, now: start, calendar: Calendar(identifier: .gregorian))
        scene.advance(to: start, size: CGSize(width: 360, height: 1))
        #expect(scene.fireworks == nil)
        scene.advance(to: start.addingTimeInterval(0.03), size: Self.size)
        let show = try #require(scene.fireworks)
        #expect(show.bursts.allSatisfy { $0.center.y > 10 })
    }
}
