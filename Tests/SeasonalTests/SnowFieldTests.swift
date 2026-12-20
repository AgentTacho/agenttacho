import CoreGraphics
import Foundation
import Testing
@testable import Seasonal

/// A deterministic generator for the simulation tests (SplitMix64).
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// The falling flakes, landing, cap, clearance and slide-off of spec 049
/// FR-003 to FR-006, FR-008 and SC-005.
@Suite struct SnowFieldTests {
    static let size = CGSize(width: 360, height: 400)

    static func catcher(_ id: UUID = UUID(), minX: CGFloat = 0, maxX: CGFloat = 360, y: CGFloat = 200,
                        clearance: CGFloat = 10, isInViewport: Bool = true) -> SnowCatcherInfo {
        SnowCatcherInfo(id: id, minX: minX, maxX: maxX, y: y, clearance: clearance, isInViewport: isInViewport)
    }

    /// One flake at a fixed spot, falling straight; it rests on the first
    /// edge it reaches unless `restDepth` lies below it.
    static func flake(x: CGFloat, y: CGFloat, radius: CGFloat = 2, speed: CGFloat = 30,
                      restDepth: CGFloat = -.infinity) -> Flake {
        Flake(baseX: x, y: y, radius: radius, speed: speed, phase: 0, sway: 0, restDepth: restDepth)
    }

    /// FR-003, SC-001: the first flakes of an opening cover the panel, so
    /// snow shows at once; later ones start just above the top edge.
    @Test func flakesStartOverThePanelAndFall() {
        var rng = SeededGenerator(seed: 1)
        var field = SnowField(size: Self.size)
        field.step(dt: 0, catchers: [], using: &rng)
        #expect(field.flakes.count >= 80 && field.flakes.count <= 120)
        #expect(field.flakes.allSatisfy { $0.y >= -SnowField.firstSpread - 2.5 && $0.y <= Self.size.height })
        #expect(field.flakes.filter { $0.y > 0 && $0.y < Self.size.height / 2 }.count >= 20)
        // Some rest on the first edge they reach, the others from a depth
        // spread over the panel and below it (FR-004).
        let firstEdge = field.flakes.filter { $0.restDepth == -.infinity }
        let deep = field.flakes.filter { $0.restDepth >= 0 && $0.restDepth <= Self.size.height * SnowField.restSpread }
        #expect(firstEdge.count + deep.count == field.flakes.count)
        #expect(firstEdge.count >= 20 && deep.count >= 40)
        #expect(field.flakes.allSatisfy { $0.radius >= 1 && $0.radius <= 2.5 })
        #expect(field.flakes.allSatisfy { $0.speed >= 18 && $0.speed <= 40 })
        let before = field.flakes.map(\.y).reduce(0, +)
        field.step(dt: 0.1, catchers: [], using: &rng)
        let after = field.flakes.map(\.y).reduce(0, +)
        #expect(after > before)
        field.flakes = []
        field.step(dt: 0, catchers: [], using: &rng)
        #expect(field.flakes.allSatisfy { $0.y < 0 && $0.y >= -SnowField.laterSpread - 2.5 })
    }

    /// FR-003, FR-004: stacked full-width bands do not stop the snow; long
    /// after the first flakes are gone, flakes still fall below the lowest
    /// band, and every band, the lowest track included, collects snow.
    @Test func flakesFallPastStackedFullWidthBands() {
        var rng = SeededGenerator(seed: 21)
        let bands = (1...6).map { _ in UUID() }
        let track = UUID()
        let catchers = bands.enumerated().map { Self.catcher($1, minX: 0, maxX: 360, y: CGFloat($0 + 1) * 50) }
            + [Self.catcher(track, minX: 60, maxX: 300, y: 380)]
        var field = SnowField(size: Self.size)
        for _ in 0..<1_200 {
            field.step(dt: 0.05, catchers: catchers, using: &rng)
        }
        #expect(field.flakes.filter { $0.y > 300 }.count >= 10)
        for id in bands + [track] {
            #expect((field.piles.heights[id] ?? []).contains { $0 > 0 })
        }
    }

    /// FR-003: a flake passes in front of the edges above its rest depth
    /// and rests on the first one at or below it.
    @Test func flakeRestsOnlyFromItsRestDepth() throws {
        var rng = SeededGenerator(seed: 22)
        let upper = UUID(), lower = UUID()
        let catchers = [Self.catcher(upper, y: 200), Self.catcher(lower, y: 300)]
        var field = SnowField(size: Self.size, spawns: false)
        field.flakes = [Self.flake(x: 100, y: 196, restDepth: 250)]
        field.step(dt: 0.1, catchers: catchers, using: &rng)
        try #require(field.flakes.count == 1)
        #expect((field.piles.heights[upper] ?? []).allSatisfy { $0 == 0 })
        field.flakes[0].y = 296
        field.step(dt: 0.1, catchers: catchers, using: &rng)
        #expect(field.flakes.isEmpty)
        #expect((field.piles.heights[lower] ?? []).contains { $0 > 0 })
    }

    /// FR-003, SC-001: a 1 pt tall first frame does not use up the first
    /// seed; the flakes cover the panel once it has its real height.
    @Test func firstSeedWaitsForTheRealPanelHeight() {
        var rng = SeededGenerator(seed: 26)
        var field = SnowField(size: CGSize(width: 360, height: 1))
        field.step(dt: 0, catchers: [], using: &rng)
        #expect(field.flakes.isEmpty)
        field.size = Self.size
        field.step(dt: 0, catchers: [], using: &rng)
        #expect(field.flakes.filter { $0.y > Self.size.height / 2 }.count >= 20)
    }

    @Test func flakeLandsOnACatcherAndRaisesItsPile() {
        var rng = SeededGenerator(seed: 2)
        let id = UUID()
        var field = SnowField(size: Self.size, spawns: false)
        field.flakes = [Self.flake(x: 100, y: 196)]
        field.step(dt: 0.1, catchers: [Self.catcher(id)], using: &rng)
        #expect(field.flakes.isEmpty)
        let pile = field.piles.heights[id] ?? []
        #expect(pile.count == 360)
        #expect(pile[100] > 0)
        #expect(pile[300] == 0)
    }

    @Test func flakesOutsideCatchersFallThrough() {
        var rng = SeededGenerator(seed: 3)
        let id = UUID()
        var field = SnowField(size: Self.size, spawns: false)
        field.flakes = [Self.flake(x: 300, y: 196)]
        field.step(dt: 0.1, catchers: [Self.catcher(id, minX: 50, maxX: 150)], using: &rng)
        #expect(field.flakes.count == 1)
        #expect((field.piles.heights[id] ?? []).allSatisfy { $0 == 0 })
    }

    /// A catcher scrolled out of the viewport takes no snow (FR-004, FR-008).
    @Test func catchersOutsideTheViewportTakeNoSnow() {
        var rng = SeededGenerator(seed: 4)
        let id = UUID()
        var field = SnowField(size: Self.size, spawns: false)
        field.flakes = [Self.flake(x: 100, y: 196)]
        field.step(dt: 0.1, catchers: [Self.catcher(id, isInViewport: false)], using: &rng)
        #expect(field.flakes.count == 1)
        #expect((field.piles.heights[id] ?? []).allSatisfy { $0 == 0 })
    }

    /// FR-008: a catcher scrolled out of the viewport keeps its pile.
    @Test func scrolledOutCatcherKeepsItsPile() {
        var rng = SeededGenerator(seed: 23)
        let id = UUID()
        var field = SnowField(size: Self.size, spawns: false)
        field.piles.heights[id] = Array(repeating: 1, count: 360)
        field.flakes = [Self.flake(x: 100, y: 196)]
        field.step(dt: 0.1, catchers: [Self.catcher(id, isInViewport: false)], using: &rng)
        #expect(field.piles.heights[id] == Array(repeating: 1, count: 360))
    }

    /// FR-005, SC-005: never above min(4, clearance), smoothed to 1 pt steps.
    @Test(arguments: [CGFloat(10), 3, 1.5])
    func pileNeverExceedsTheCapOrClearance(clearance: CGFloat) {
        var rng = SeededGenerator(seed: 5)
        let id = UUID()
        let catcher = Self.catcher(id, minX: 0, maxX: 360, clearance: clearance)
        var field = SnowField(size: Self.size, spawns: false)
        for landing in 0..<10_000 {
            let x = CGFloat(landing % 359) + 0.5
            field.flakes = [Self.flake(x: x, y: 150)]
            field.step(dt: 2, catchers: [catcher], using: &rng)
        }
        let pile = field.piles.heights[id] ?? []
        let limit = Float(min(4, clearance))
        #expect(pile.allSatisfy { $0 <= limit + 0.0001 })
        #expect(pile.contains { $0 >= limit - 0.01 })
        for index in pile.indices.dropFirst() {
            #expect(abs(pile[index] - pile[index - 1]) <= 1.0001)
        }
    }

    /// FR-006: a landing within 3 pt of an open end slides off and keeps
    /// falling.
    @Test func landingNearAnOpenEndSlidesOff() {
        var rng = SeededGenerator(seed: 6)
        let id = UUID()
        let catcher = Self.catcher(id, minX: 100, maxX: 200)
        var field = SnowField(size: Self.size, spawns: false)
        field.flakes = [Self.flake(x: 101.5, y: 196), Self.flake(x: 198.5, y: 196)]
        field.step(dt: 0.1, catchers: [catcher], using: &rng)
        #expect(field.flakes.count == 2)
        #expect((field.piles.heights[id] ?? []).allSatisfy { $0 == 0 })
        #expect(field.flakes[0].x < 100)
        #expect(field.flakes[1].x > 200)
    }

    /// FR-006: a landing beyond 3 pt of an open end rests.
    @Test func landingBeyondTheSlideOffDistanceRests() throws {
        var rng = SeededGenerator(seed: 24)
        let id = UUID()
        var field = SnowField(size: Self.size, spawns: false)
        field.flakes = [Self.flake(x: 103.5, y: 196), Self.flake(x: 196.5, y: 196)]
        field.step(dt: 0.1, catchers: [Self.catcher(id, minX: 100, maxX: 200)], using: &rng)
        #expect(field.flakes.isEmpty)
        let pile = try #require(field.piles.heights[id])
        try #require(pile.count == 100)
        #expect(pile[3] > 0)
        #expect(pile[96] > 0)
    }

    /// FR-006: an end next to a catcher at another height is open.
    @Test func endNextToACatcherAtAnotherHeightIsOpen() throws {
        var rng = SeededGenerator(seed: 25)
        let left = UUID(), right = UUID()
        var field = SnowField(size: Self.size, spawns: false)
        field.flakes = [Self.flake(x: 149, y: 196)]
        field.step(dt: 0.1, catchers: [Self.catcher(left, minX: 50, maxX: 150, y: 200),
                                        Self.catcher(right, minX: 150, maxX: 250, y: 210)], using: &rng)
        let flake = try #require(field.flakes.first)
        #expect(field.flakes.count == 1)
        #expect(flake.x > 150)
        #expect((field.piles.heights[left] ?? []).allSatisfy { $0 == 0 })
    }

    /// FR-006: ends at the panel border are not open.
    @Test func endsAtThePanelBorderAreClosed() {
        var rng = SeededGenerator(seed: 7)
        let id = UUID()
        var field = SnowField(size: Self.size, spawns: false)
        field.flakes = [Self.flake(x: 1, y: 196), Self.flake(x: 359, y: 196)]
        field.step(dt: 0.1, catchers: [Self.catcher(id, minX: 0.3, maxX: 359.8)], using: &rng)
        #expect(field.flakes.isEmpty)
    }

    /// FR-006: an end touching another catcher's end at the same y is not
    /// open.
    @Test func endsTouchingAnotherCatcherAreClosed() {
        var rng = SeededGenerator(seed: 8)
        let left = UUID(), right = UUID()
        var field = SnowField(size: Self.size, spawns: false)
        field.flakes = [Self.flake(x: 149, y: 196), Self.flake(x: 151, y: 196)]
        field.step(dt: 0.1, catchers: [Self.catcher(left, minX: 50, maxX: 150),
                                        Self.catcher(right, minX: 150, maxX: 250)], using: &rng)
        #expect(field.flakes.isEmpty)
        #expect((field.piles.heights[left] ?? []).contains { $0 > 0 })
        #expect((field.piles.heights[right] ?? []).contains { $0 > 0 })
    }

    /// FR-005: a clearance that drops (the footer once the sections scroll)
    /// trims the pile on the next step.
    @Test func loweredClearanceTrimsThePile() {
        var rng = SeededGenerator(seed: 9)
        let id = UUID()
        var field = SnowField(size: Self.size, spawns: false)
        field.piles.heights[id] = Array(repeating: 3, count: 360)
        field.step(dt: 0.1, catchers: [Self.catcher(id, clearance: 10)], using: &rng)
        #expect(field.piles.heights[id]?.max() == 3)
        field.step(dt: 0.1, catchers: [Self.catcher(id, clearance: 0)], using: &rng)
        #expect(field.piles.heights[id]?.max() == 0)
    }

    /// A pinned catcher outside any scroll view (the footer) always counts as
    /// in the viewport and takes snow.
    @Test func pinnedCatcherTakesSnow() {
        var rng = SeededGenerator(seed: 10)
        let id = UUID()
        let footer = SnowCatcherInfo.resolve(id: id, frame: CGRect(x: 0, y: 380, width: 360, height: 20), clearance: 10,
                                             insideViewport: false, viewport: CGRect(x: 0, y: 0, width: 360, height: 300))
        #expect(footer.isInViewport)
        let scrolledAway = SnowCatcherInfo.resolve(id: UUID(), frame: CGRect(x: 0, y: 320, width: 360, height: 20),
                                                   clearance: 10, insideViewport: true,
                                                   viewport: CGRect(x: 0, y: 0, width: 360, height: 300))
        #expect(!scrolledAway.isInViewport)
        var field = SnowField(size: Self.size, spawns: false)
        field.flakes = [Self.flake(x: 100, y: 376)]
        field.step(dt: 0.1, catchers: [footer], using: &rng)
        #expect(field.flakes.isEmpty)
        #expect((field.piles.heights[id] ?? []).contains { $0 > 0 })
    }

    @Test func flakesBelowThePanelAreRemoved() {
        var rng = SeededGenerator(seed: 11)
        var field = SnowField(size: Self.size, spawns: false)
        field.flakes = [Self.flake(x: 100, y: 399)]
        field.step(dt: 1, catchers: [], using: &rng)
        #expect(field.flakes.isEmpty)
    }
}
