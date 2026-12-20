import CoreGraphics
import Foundation

/// The sleigh's one crossing in an opening (spec 049 FR-009, FR-010, plan
/// D3): after a random delay of 2 to 8 s it crosses the panel in 4 to 6 s,
/// left to right or right to left, at a height in the panel's middle 70%,
/// bobbing about 2 pt, with the reindeer galloping at about 8 frames per
/// second. Pure, so tests drive it with a seeded generator.
struct SantaFlight: Sendable, Equatable {
    /// The bob's amplitude in pt and frequency in Hz.
    static let bobAmplitude: CGFloat = 2
    static let bobFrequency: Double = 1.2
    /// The gallop frames per second.
    static let framesPerSecond: Double = 8
    /// The number of gallop frames.
    static let frameCount = 4

    /// Seconds after the opening before the sleigh enters.
    var delay: Double
    /// Seconds the crossing takes.
    var duration: Double
    var leftToRight: Bool
    /// The flight's vertical center as a fraction of the panel height.
    var centerFraction: CGFloat

    init(delay: Double, duration: Double, leftToRight: Bool, centerFraction: CGFloat) {
        self.delay = delay
        self.duration = duration
        self.leftToRight = leftToRight
        self.centerFraction = centerFraction
    }

    /// A random flight within the spec's ranges (spec 049 FR-009).
    static func plan<G: RandomNumberGenerator>(using generator: inout G) -> SantaFlight {
        SantaFlight(delay: Double.random(in: 2...8, using: &generator),
                    duration: Double.random(in: 4...6, using: &generator),
                    leftToRight: Bool.random(using: &generator),
                    centerFraction: CGFloat.random(in: 0.15...0.85, using: &generator))
    }

    /// True for a right-to-left flight: the artwork faces right, so it is
    /// mirrored to keep Santa behind the reindeer (spec 049 FR-010).
    var isMirrored: Bool { !leftToRight }

    /// The sprite's center `t` seconds after the opening, nil before it
    /// enters and after it left. It starts and ends fully outside the
    /// panel (spec 049 FR-009).
    func position(at t: Double, panelSize: CGSize, spriteWidth: CGFloat) -> CGPoint? {
        let age = t - delay
        guard age >= 0, age < duration else { return nil }
        let progress = CGFloat(age / duration)
        let start = -spriteWidth / 2
        let end = panelSize.width + spriteWidth / 2
        let x = leftToRight ? start + (end - start) * progress : end - (end - start) * progress
        let bob = Self.bobAmplitude * CGFloat(sin(2 * .pi * Self.bobFrequency * age))
        return CGPoint(x: x, y: panelSize.height * centerFraction + bob)
    }

    /// The gallop frame `t` seconds after the opening: 0, 1, 2, 3 in turn
    /// (spec 049 FR-010).
    func frameIndex(at t: Double) -> Int {
        let age = max(t - delay, 0)
        return Int(age * Self.framesPerSecond) % Self.frameCount
    }
}
