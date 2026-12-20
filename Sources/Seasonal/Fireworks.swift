import CoreGraphics
import Foundation

/// One spark of a burst at a moment (spec 049 FR-011).
struct Spark: Sendable, Equatable {
    var position: CGPoint
    /// 1 at the burst, falling to 0 at the end of its life.
    var opacity: Double
    /// The index into the overlay's firework colors.
    var colorIndex: Int
}

/// One firework burst: a ring of sparks flying out from its center, pulled
/// down by gravity and fading (spec 049 FR-011, data-model "FireworksShow").
struct FireworkBurst: Sendable, Equatable {
    /// One spark's flight: direction in radians and initial speed in pt/s
    /// (spec 049 FR-011).
    struct Particle: Sendable, Equatable {
        var angle: Double
        var speed: Double
    }

    /// Seconds after the opening at which the burst goes off.
    var start: Double
    var center: CGPoint
    /// Seconds the sparks stay visible.
    var life: Double
    var colorIndex: Int
    var particles: [Particle]

    /// The downward pull in pt/s².
    static let gravity: Double = 70

    /// The burst's sparks at `t` seconds after the opening, none before it
    /// goes off or after its life (spec 049 FR-011).
    func sparks(at t: Double) -> [Spark] {
        let age = t - start
        guard age >= 0, age < life else { return [] }
        let opacity = pow(1 - age / life, 1.5)
        return particles.map { particle in
            let x = Double(center.x) + cos(particle.angle) * particle.speed * age
            let y = Double(center.y) + sin(particle.angle) * particle.speed * age + 0.5 * Self.gravity * age * age
            return Spark(position: CGPoint(x: x, y: y), opacity: opacity, colorIndex: colorIndex)
        }
    }
}

/// The New Year show (spec 049 FR-011, plan D4): 16 to 20 bursts spread over
/// 10 s in the panel's upper two thirds; the greeting fades in from 3.0 to
/// 3.6 s while the fireworks go on. Under Reduce Motion the controller plans
/// no show and shows the greeting at once (FR-021).
struct FireworksShow: Sendable, Equatable {
    /// The seconds the bursts take; the last spark is gone by then.
    static let duration: Double = 10
    /// The seconds after the opening at which the greeting starts fading in.
    static let greetingStart: Double = 3
    /// The seconds the greeting's fade takes.
    static let fade: Double = 0.6
    /// The number of firework colors the overlay provides.
    static let colorCount = 5

    var bursts: [FireworkBurst]

    /// Plans a show for a panel of `size`, none for an empty panel (spec 049
    /// FR-011).
    static func plan<G: RandomNumberGenerator>(size: CGSize, using generator: inout G) -> FireworksShow {
        guard size.width > 0, size.height > 0 else { return FireworksShow(bursts: []) }
        let count = Int.random(in: 16...20, using: &generator)
        // The bursts go off evenly over the show, the last one late enough
        // to fade out just before its end.
        let slot = (duration - 1.7) / Double(count - 1)
        var bursts: [FireworkBurst] = []
        for index in 0..<count {
            let life = Double.random(in: 1.2...1.6, using: &generator)
            let start = min(Double(index) * slot + Double.random(in: 0...0.3, using: &generator),
                            duration - life - 0.05)
            let center = CGPoint(x: CGFloat.random(in: 0.15...0.85, using: &generator) * size.width,
                                 y: CGFloat.random(in: 0.1...0.6, using: &generator) * size.height)
            let sparkCount = Int.random(in: 24...36, using: &generator)
            let particles = (0..<sparkCount).map { spark in
                FireworkBurst.Particle(angle: Double(spark) / Double(sparkCount) * 2 * .pi
                                           + Double.random(in: -0.1...0.1, using: &generator),
                                       speed: Double.random(in: 45...80, using: &generator))
            }
            bursts.append(FireworkBurst(start: start, center: center, life: life,
                                        colorIndex: Int.random(in: 0..<colorCount, using: &generator),
                                        particles: particles))
        }
        return FireworksShow(bursts: bursts)
    }

    /// Every visible spark at `t` seconds after the opening (spec 049
    /// FR-011).
    func sparks(at t: Double) -> [Spark] {
        bursts.flatMap { $0.sparks(at: t) }
    }

    /// The greeting's opacity at `t` seconds after the opening: 0 until 3 s,
    /// rising to 1 at 3.6 s (spec 049 FR-011).
    static func greetingOpacity(at t: Double) -> Double {
        min(max((t - greetingStart) / fade, 0), 1)
    }
}
