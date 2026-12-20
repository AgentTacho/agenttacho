import CoreGraphics
import Foundation

/// One snow catcher's top edge in panel coordinates (spec 049 FR-004,
/// FR-005, data-model "SnowCatcherInfo").
struct SnowCatcherInfo: Sendable, Equatable {
    /// The catcher modifier's own id, stable across openings (spec 049 FR-008).
    var id: UUID
    var minX: CGFloat
    var maxX: CGFloat
    /// The top edge.
    var y: CGFloat
    /// The free space above the edge up to the nearest text (spec 049 FR-005).
    var clearance: CGFloat
    /// False while the edge is scrolled out of the sections' viewport; such
    /// a catcher takes no snow (spec 049 FR-008).
    var isInViewport: Bool

    init(id: UUID, minX: CGFloat, maxX: CGFloat, y: CGFloat, clearance: CGFloat, isInViewport: Bool) {
        self.id = id
        self.minX = minX
        self.maxX = maxX
        self.y = y
        self.clearance = clearance
        self.isInViewport = isInViewport
    }

    /// A catcher from its frame in the panel: one inside the scroll view is
    /// in the viewport while its edge lies in the viewport's visible frame,
    /// one outside it (the pinned footer) always is (spec 049 plan D2).
    static func resolve(id: UUID, frame: CGRect, clearance: CGFloat, insideViewport: Bool,
                               viewport: CGRect?) -> SnowCatcherInfo {
        var visible = true
        if insideViewport, let viewport {
            visible = frame.minY >= viewport.minY && frame.minY <= viewport.maxY
        }
        return SnowCatcherInfo(id: id, minX: frame.minX, maxX: frame.maxX, y: frame.minY,
                               clearance: clearance, isInViewport: visible)
    }

    /// The number of 1 pt pile columns along the edge.
    var columns: Int { max(0, Int((maxX - minX).rounded(.up))) }
}

/// The snow resting on the snow catchers, per catcher id, as one height per
/// 1 pt column (spec 049 FR-005, FR-007, FR-008). Memory only, so an app
/// restart clears it.
struct SnowPiles: Sendable, Equatable {
    /// The highest a pile grows when the clearance allows it (spec 049 FR-005).
    static let cap: Float = 4
    /// The even layer shown under Reduce Motion (spec 049 FR-021).
    static let staticLayerHeight: Float = 2

    /// The local day the piles belong to (spec 049 FR-007).
    private(set) var day: DateComponents?
    /// The pile heights per catcher id (spec 049 FR-005).
    var heights: [UUID: [Float]] = [:]

    init() {}

    /// Clears the piles when `date` falls on another local day than the
    /// piles (spec 049 FR-007).
    mutating func startDay(of date: Date, calendar: Calendar) {
        let today = calendar.dateComponents([.year, .month, .day], from: date)
        if today != day {
            heights = [:]
            day = today
        }
    }

    /// The highest a pile on a catcher with this clearance may be (spec 049 FR-005).
    static func limit(clearance: CGFloat) -> Float {
        max(0, min(cap, Float(clearance)))
    }

    /// The static layer's height under Reduce Motion (spec 049 FR-021).
    static func staticHeight(clearance: CGFloat) -> Float {
        max(0, min(staticLayerHeight, Float(clearance)))
    }

    /// The static even layer of a catcher `width` points wide under Reduce
    /// Motion (spec 049 FR-021).
    static func staticLayer(width: CGFloat, clearance: CGFloat) -> [Float] {
        Array(repeating: staticHeight(clearance: clearance), count: max(0, Int(width.rounded(.up))))
    }
}

/// One falling flake (spec 049 data-model "Flake"). It lives only while the
/// dropdown is open.
struct Flake: Sendable, Equatable {
    /// The x the sway swings around.
    var baseX: CGFloat
    var y: CGFloat
    var radius: CGFloat
    /// The fall speed in pt/s.
    var speed: CGFloat
    /// The sway phase in radians.
    var phase: CGFloat
    /// The sway amplitude in pt.
    var sway: CGFloat
    /// The panel y from which on the flake comes to rest on the next snow
    /// catcher edge it reaches; it passes in front of the edges above it and
    /// keeps falling, so full-width bands do not stop the snow over the rest
    /// of the panel, and every depth gets snow (spec 049 FR-003, FR-004).
    /// Minus infinity rests on the first edge; below the panel, never.
    var restDepth: CGFloat

    init(baseX: CGFloat, y: CGFloat, radius: CGFloat, speed: CGFloat, phase: CGFloat, sway: CGFloat,
         restDepth: CGFloat = -.infinity) {
        self.baseX = baseX
        self.y = y
        self.radius = radius
        self.speed = speed
        self.phase = phase
        self.sway = sway
        self.restDepth = restDepth
    }

    /// The flake's current x.
    var x: CGFloat { baseX + sway * sin(phase) }
}

/// The snow simulation (spec 049 FR-003 to FR-008, plan D2): flakes fall
/// over the panel, land on the top edges of snow catchers in the viewport,
/// slide off open ends and pile up to the lower of the cap and the
/// catcher's clearance. A value type stepped with an injected generator, so
/// tests are deterministic.
struct SnowField: Sendable {
    /// The live flakes kept while snowing (spec 049 FR-003).
    static let targetFlakes = 100
    /// The distance from an open end within which a landing slides off
    /// (spec 049 FR-006).
    static let slideOff: CGFloat = 3
    /// The tolerance for an end touching the panel border or another end
    /// (spec 049 FR-006).
    static let touch: CGFloat = 0.5
    /// The sway's angular speed in radians per second.
    static let swaySpeed: CGFloat = 1.6
    /// The share of spawned flakes that rest on the first edge they reach,
    /// so the edges near the top collect snow too (spec 049 FR-004).
    static let firstEdgeShare = 0.4
    /// The other spawned flakes' rest depths spread evenly over this many
    /// panel heights, so a third of them never rest and keep falling to the
    /// bottom (spec 049 FR-003, FR-004).
    static let restSpread: CGFloat = 1.5
    /// The smallest panel height the first flakes are spread over: on the
    /// first opening after launch the panel can be 1 pt tall for a frame
    /// (spec 049 FR-003, SC-001).
    static let minimumSeedHeight: CGFloat = 60
    /// The band above the panel's top edge in which the first flakes of an
    /// opening start; the others start inside the panel, so snow shows at
    /// once (spec 049 SC-001).
    static let firstSpread: CGFloat = 40
    /// The band above the top edge in which later flakes start.
    static let laterSpread: CGFloat = 12

    /// The panel's size in points.
    var size: CGSize
    /// False under Reduce Motion and in tests that place flakes by hand
    /// (spec 049 FR-021).
    var spawns: Bool
    var flakes: [Flake] = []
    /// The piles, kept across openings (spec 049 FR-007).
    var piles = SnowPiles()
    private var seeded = false

    init(size: CGSize, spawns: Bool = true) {
        self.size = size
        self.spawns = spawns
    }

    /// Drops the opening's flakes; the piles stay (spec 049 FR-020).
    mutating func clearFlakes() {
        flakes = []
        seeded = false
    }

    /// Advances the simulation by `dt` seconds against the current catchers
    /// (spec 049 FR-003 to FR-008).
    mutating func step<G: RandomNumberGenerator>(dt: Double, catchers: [SnowCatcherInfo],
                                                        using generator: inout G) {
        let dt = CGFloat(max(0, dt))
        preparePiles(for: catchers)
        spawn(using: &generator)

        var kept: [Flake] = []
        kept.reserveCapacity(flakes.count)
        for var flake in flakes {
            let previousBottom = flake.y + flake.radius
            flake.y += flake.speed * dt
            flake.phase += Self.swaySpeed * dt
            if let landing = landing(of: flake, previousBottom: previousBottom, catchers: catchers) {
                let catcher = catchers[landing]
                if let end = openEnd(near: flake.x, of: catcher, among: catchers) {
                    // Slides off the open end and keeps falling (FR-006).
                    flake.baseX = end == .left ? catcher.minX - flake.radius - Self.touch
                                               : catcher.maxX + flake.radius + Self.touch
                    flake.sway = 0
                    kept.append(flake)
                } else {
                    deposit(flake, on: catcher)
                }
                continue
            }
            if flake.y - flake.radius <= size.height {
                kept.append(flake)
            }
        }
        flakes = kept
    }

    private enum End { case left, right }

    /// Sizes the piles to their catchers, drops the piles of catchers that no
    /// longer report (spec 049 FR-008) and trims every pile to its current limit, so a
    /// clearance that drops never leaves snow over text (FR-005).
    private mutating func preparePiles(for catchers: [SnowCatcherInfo]) {
        let ids = Set(catchers.map(\.id))
        for id in piles.heights.keys where !ids.contains(id) {
            piles.heights[id] = nil
        }
        // A frame that briefly reports no width (a layout pass) keeps its
        // pile; the catcher still exists (FR-008).
        for catcher in catchers where catcher.columns > 0 {
            var pile = piles.heights[catcher.id] ?? []
            let columns = catcher.columns
            if pile.count > columns {
                pile.removeLast(pile.count - columns)
            } else if pile.count < columns {
                pile.append(contentsOf: repeatElement(0, count: columns - pile.count))
            }
            let limit = SnowPiles.limit(clearance: catcher.clearance)
            for index in pile.indices where pile[index] > limit {
                pile[index] = limit
            }
            piles.heights[catcher.id] = pile
        }
    }

    /// Keeps about `targetFlakes` alive. The first flakes of an opening are
    /// spread from just above the top edge down over the whole panel, so
    /// snow shows at once (spec 049 FR-003, SC-001); later ones start just
    /// above the top edge.
    private mutating func spawn<G: RandomNumberGenerator>(using generator: inout G) {
        guard spawns, size.width > 0, seeded || size.height >= Self.minimumSeedHeight else { return }
        let top = seeded ? -Self.laterSpread : -Self.firstSpread
        let bottom = seeded ? 0 : max(size.height, 0)
        while flakes.count < Self.targetFlakes {
            let radius = CGFloat.random(in: 1...2.5, using: &generator)
            flakes.append(Flake(baseX: CGFloat.random(in: 0...size.width, using: &generator),
                                y: CGFloat.random(in: top...bottom, using: &generator) - radius,
                                radius: radius,
                                speed: CGFloat.random(in: 18...40, using: &generator),
                                phase: CGFloat.random(in: 0...(2 * .pi), using: &generator),
                                sway: CGFloat.random(in: 0...3, using: &generator),
                                restDepth: Double.random(in: 0..<1, using: &generator) < Self.firstEdgeShare
                                    ? -.infinity
                                    : CGFloat.random(in: 0...(size.height * Self.restSpread), using: &generator)))
        }
        seeded = true
    }

    /// The catcher at or below the flake's rest depth whose surface (edge
    /// plus pile) the flake's bottom crossed in this step, the highest one
    /// when several were crossed (spec 049 FR-003, FR-004).
    private func landing(of flake: Flake, previousBottom: CGFloat, catchers: [SnowCatcherInfo]) -> Int? {
        let bottom = flake.y + flake.radius
        let x = flake.x
        var best: (index: Int, surface: CGFloat)?
        for (index, catcher) in catchers.enumerated() where catcher.isInViewport && catcher.y >= flake.restDepth {
            guard x >= catcher.minX, x <= catcher.maxX else { continue }
            let surface = catcher.y - CGFloat(pileHeight(at: x, of: catcher))
            guard previousBottom <= surface, bottom >= surface else { continue }
            if best == nil || surface < best!.surface {
                best = (index, surface)
            }
        }
        return best?.index
    }

    private func column(at x: CGFloat, of catcher: SnowCatcherInfo) -> Int {
        min(max(Int(x - catcher.minX), 0), max(catcher.columns - 1, 0))
    }

    private func pileHeight(at x: CGFloat, of catcher: SnowCatcherInfo) -> Float {
        guard let pile = piles.heights[catcher.id], !pile.isEmpty else { return 0 }
        return pile[column(at: x, of: catcher)]
    }

    /// The open end within the slide-off distance of `x`, if any. An end is
    /// open unless it touches the panel border or another catcher's end at
    /// the same y (spec 049 FR-006).
    private func openEnd(near x: CGFloat, of catcher: SnowCatcherInfo, among catchers: [SnowCatcherInfo]) -> End? {
        if x - catcher.minX < Self.slideOff, isOpen(endX: catcher.minX, of: catcher, among: catchers) {
            return .left
        }
        if catcher.maxX - x < Self.slideOff, isOpen(endX: catcher.maxX, of: catcher, among: catchers) {
            return .right
        }
        return nil
    }

    private func isOpen(endX: CGFloat, of catcher: SnowCatcherInfo, among catchers: [SnowCatcherInfo]) -> Bool {
        if endX <= Self.touch || endX >= size.width - Self.touch { return false }
        for other in catchers where other.id != catcher.id && abs(other.y - catcher.y) <= Self.touch {
            if abs(other.minX - endX) <= Self.touch || abs(other.maxX - endX) <= Self.touch { return false }
        }
        return true
    }

    /// Adds the flake's snow around its column, capped at the catcher's limit
    /// (spec 049 FR-005), then smooths the pile so neighbors differ by at most 1 pt.
    private mutating func deposit(_ flake: Flake, on catcher: SnowCatcherInfo) {
        guard var pile = piles.heights[catcher.id], !pile.isEmpty else { return }
        let limit = SnowPiles.limit(clearance: catcher.clearance)
        let center = column(at: flake.x, of: catcher)
        let amount = Float(flake.radius) * 0.35
        for offset in -1...1 {
            let index = center + offset
            guard pile.indices.contains(index) else { continue }
            let share = offset == 0 ? amount : amount * 0.55
            pile[index] = min(limit, pile[index] + share)
        }
        Self.smooth(&pile)
        piles.heights[catcher.id] = pile
    }

    /// Lowers columns so neighbors differ by at most 1 pt; a forward and a
    /// backward pass suffice because heights only go down (spec 049 plan D2).
    static func smooth(_ pile: inout [Float]) {
        guard pile.count > 1 else { return }
        for index in 1..<pile.count where pile[index] > pile[index - 1] + 1 {
            pile[index] = pile[index - 1] + 1
        }
        for index in stride(from: pile.count - 2, through: 0, by: -1) where pile[index] > pile[index + 1] + 1 {
            pile[index] = pile[index + 1] + 1
        }
    }
}
