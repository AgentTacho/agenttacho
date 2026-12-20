import CoreGraphics
import Foundation
import Testing
@testable import Seasonal

/// The sleigh's flight of spec 049 FR-009 and FR-010.
@Suite struct SantaFlightTests {
    static let size = CGSize(width: 360, height: 480)
    static let spriteWidth: CGFloat = 104

    @Test(arguments: UInt64(1)...UInt64(50))
    func planRanges(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let flight = SantaFlight.plan(using: &rng)
        #expect(flight.delay >= 2 && flight.delay <= 8)
        #expect(flight.duration >= 4 && flight.duration <= 6)
        #expect(flight.centerFraction >= 0.15 && flight.centerFraction <= 0.85)
        #expect(flight.isMirrored == !flight.leftToRight)
    }

    @Test func bothDirectionsOccur() {
        var rng = SeededGenerator(seed: 99)
        let directions = Set((0..<100).map { _ in SantaFlight.plan(using: &rng).leftToRight })
        #expect(directions == [true, false])
    }

    @Test(arguments: [true, false])
    func positionOverTheFlight(leftToRight: Bool) throws {
        let flight = SantaFlight(delay: 3, duration: 5, leftToRight: leftToRight, centerFraction: 0.5)
        #expect(flight.position(at: 2.9, panelSize: Self.size, spriteWidth: Self.spriteWidth) == nil)
        #expect(flight.position(at: 8.01, panelSize: Self.size, spriteWidth: Self.spriteWidth) == nil)
        var previous: CGFloat?
        var maxDeviation: CGFloat = 0
        for step in 0...100 {
            let t = 3 + Double(step) * 0.0499
            let point = try #require(flight.position(at: t, panelSize: Self.size, spriteWidth: Self.spriteWidth))
            #expect(abs(point.y - Self.size.height * 0.5) <= 2.0001)
            maxDeviation = max(maxDeviation, abs(point.y - Self.size.height * 0.5))
            if let previous {
                #expect(leftToRight ? point.x > previous : point.x < previous)
            }
            previous = point.x
        }
        // The sleigh bobs by about 2 pt (FR-009).
        #expect(maxDeviation >= 1.5)
        // The sleigh enters and leaves fully outside the panel.
        let first = try #require(flight.position(at: 3, panelSize: Self.size, spriteWidth: Self.spriteWidth))
        let last = try #require(flight.position(at: 7.999, panelSize: Self.size, spriteWidth: Self.spriteWidth))
        let half = Self.spriteWidth / 2
        if leftToRight {
            #expect(first.x + half <= 0.5)
            #expect(last.x - half >= Self.size.width - 0.5)
        } else {
            #expect(first.x - half >= Self.size.width - 0.5)
            #expect(last.x + half <= 0.5)
        }
    }

    @Test func gallopFramesCycleAtAboutEightPerSecond() {
        let flight = SantaFlight(delay: 2, duration: 5, leftToRight: true, centerFraction: 0.5)
        let frames = (0..<8).map { flight.frameIndex(at: 2 + Double($0) * 0.125 + 0.01) }
        #expect(frames == [0, 1, 2, 3, 0, 1, 2, 3])
    }
}
