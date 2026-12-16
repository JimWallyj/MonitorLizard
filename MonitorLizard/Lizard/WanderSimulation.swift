//
//  WanderSimulation.swift
//  MonitorLizard
//
//  Phase 1 placeholder movement. A head wanders toward random targets with a
//  water monitor's side-to-side "sashay", occasionally stopping to look
//  around, and the spine follows it like a chain. This is the seed of the
//  procedural animation that will later drive the real 3D model's skeleton.
//
//  Marked `nonisolated` because it is plain math with no UI, and it's called
//  from SwiftUI's Canvas drawing code.
//

import CoreGraphics
import Foundation

/// A small seedable random number generator (SplitMix64), so a simulation can
/// be replayed exactly in tests.
nonisolated struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

nonisolated struct WanderSimulation {

    /// Test switch (Phase 2): stop at every target and rest 10–20 s, to watch breathing.
    nonisolated static let longRestsKey = "lizardLongRests"

    struct Config {
        /// Natural walk: the most each spine joint may bend (radians). The body can't fold
        /// into a hairpin, so in a tight turn the hips swing and the tail sweeps round. nil = no limit.
        var maxBend: CGFloat? = nil
        /// Side view: how far back from a ledge's front edge the head may go (points of depth).
        var ledgeDepth: CGFloat = 24
        var walkSpeed: CGFloat = 22              // points per second (slowed from 35 on 2026-11-23: a prowl)
        var maxTurnRate: CGFloat = 1.4           // radians per second
        var segmentCount = 16                    // spine points, head first
        var segmentSpacing: CGFloat = 8          // points between spine points
        var margin: CGFloat = 60                 // stay this far from the screen edges
        var arrivalDistance: CGFloat = 30        // "close enough" to a target
        var strideLength: CGFloat = 36           // distance for one full leg cycle
        var swayAmount: CGFloat = 0.35           // radians of side-to-side sashay
        var pauseChance: Double = 0.35           // chance of stopping on reaching a target
        var pauseRange: ClosedRange<Double> = 2.0...6.0   // seconds (Phase 6 step 1: was 0.8…3)
        var maxTimeStep: Double = 0.1            // longer gaps (e.g. after Pause) are clamped
        var waypointArrival: CGFloat = 10        // "close enough" to a waypoint on a planned route
        var routeTurnRate: CGFloat = 3.0         // sharper turns on a route, to round window corners
    }

    var config: Config

    /// Spine points from the head (index 0) to the tail tip.
    private(set) var spine: [CGPoint]
    /// Direction the head is travelling, in radians (sway not included).
    private(set) var heading: CGFloat
    /// Where the lizard is currently heading.
    private(set) var target: CGPoint
    /// 0 ..< 2π; advances with distance walked and drives the legs and sway.
    private(set) var stridePhase: CGFloat = 0
    /// Seconds left in the current "stop and look around" pause.
    private(set) var pauseRemaining: Double = 0

    private var rng: SeededRandom
    /// A planned route (e.g. along a window edge), followed in order before wandering resumes.
    private(set) var waypoints: [CGPoint] = []

    var head: CGPoint { spine[0] }
    var isWalking: Bool { pauseRemaining <= 0 }

    /// Phase 4 step 2: stay stopped until `endRest()` (a bask or a look around).
    mutating func holdRest() { pauseRemaining = .greatestFiniteMagnitude }
    mutating func endRest() { pauseRemaining = 0 }
    /// Phase 4 step 6: stop where it is for a while (a stop along the way, not at a target).
    mutating func stop(for seconds: Double) { pauseRemaining = max(pauseRemaining, seconds) }
    var isFollowingRoute: Bool { !waypoints.isEmpty }

    /// Side view: pick wander targets only to the left or right, so the lizard stays in profile.
    var levelWalking = false
    /// Side view: the depth line it walks along (set when the side view starts). After a turn
    /// it steers back onto this line instead of staying at the new depth (which reads as floating).
    var laneY: CGFloat?
    /// Round 2b safety net: how long the head has been walking without getting anywhere, and how
    /// many times a fresh target was picked because of it (the animator logs it).
    private var stuckTime: Double = 0
    private(set) var unstuckCount = 0
    /// Side view (Phase 3 step 2): the stretch of ledge the head may head for. nil = anywhere.
    var walkRangeX: ClosedRange<CGFloat>? {
        didSet {
            // Round 2: a target picked before the ledge got shorter (a window moved over it)
            // must be brought back onto the ledge, or the lizard walks off the end behind the window.
            if let r = walkRangeX, levelWalking { target.x = min(max(target.x, r.lowerBound), r.upperBound) }
            // Round 2d: and on the walking line in depth (a target left over from before, turned
            // into the surface's coordinates, could lie far "behind" it: the lizard then pushed
            // into the depth limit and crawled, then stalled).
            if walkRangeX != nil, levelWalking, let lane = laneY, waypoints.isEmpty { target.y = lane }
        }
    }

    /// Turns the lizard's coordinates by `angle` about the origin (Phase 3 step 4: switching
    /// between screen coordinates and a window side's coordinates; on screen nothing moves).
    mutating func rotate(by angle: CGFloat) {
        guard angle != 0 else { return }
        let c = cos(angle), s = sin(angle)
        func r(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * c - p.y * s, y: p.x * s + p.y * c) }
        spine = spine.map(r)
        target = r(target)
        waypoints = waypoints.map(r)
        heading = Self.normalizedAngle(heading + angle)
    }

    /// Moves the whole lizard sideways (it rides along when its ledge's window moves).
    mutating func shift(by dx: CGFloat, dy: CGFloat = 0) {
        guard dx != 0 || dy != 0 else { return }
        spine = spine.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        target = CGPoint(x: target.x + dx, y: target.y + dy)
        waypoints = waypoints.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
    }
    /// Phase 5 step 2: scales the lizard's coordinates by `f` about the origin (the lizard's size
    /// changed: the world it walks in is measured in lizard-sized units, so the same screen spot has
    /// new coordinates). On screen nothing moves.
    mutating func scale(by f: CGFloat) {
        guard f != 1, f > 0 else { return }
        func s(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * f, y: p.y * f) }
        spine = spine.map(s)
        target = s(target)
        waypoints = waypoints.map(s)
        obstacles = obstacles.map { CGRect(x: $0.minX * f, y: $0.minY * f, width: $0.width * f, height: $0.height * f) }
        laneY = laneY.map { $0 * f }
        walkRangeX = walkRangeX.map { ($0.lowerBound * f)...($0.upperBound * f) }
        // The body itself keeps its own length in lizard units: re-space it about its middle, so on
        // screen it grows or shrinks around its centre.
        let n = spine.count, c = n / 2, gap = config.segmentSpacing
        func step(_ from: CGPoint, toward p: CGPoint) -> CGPoint {
            let d = hypot(p.x - from.x, p.y - from.y)
            guard d > 0.0001 else { return p }
            return CGPoint(x: from.x + (p.x - from.x) / d * gap, y: from.y + (p.y - from.y) / d * gap)
        }
        if c + 1 < n { for i in (c + 1)..<n { spine[i] = step(spine[i - 1], toward: spine[i]) } }
        if c > 0 { for i in stride(from: c - 1, through: 0, by: -1) { spine[i] = step(spine[i + 1], toward: spine[i]) } }
    }

    /// Areas wander targets should avoid (e.g. windows, so it doesn't head behind them).
    var obstacles: [CGRect] = []

    /// Walk through `points` in order (an empty list cancels the current route).
    mutating func follow(_ points: [CGPoint]) {
        waypoints = points
        if let first = points.first { target = first }
    }

    init(start: CGPoint,
         heading: CGFloat = 0,
         bounds: CGRect,
         config: Config = Config(),
         seed: UInt64 = .random(in: .min ... .max)) {
        self.config = config
        self.heading = heading
        self.rng = SeededRandom(seed: seed)

        // Lay the spine out in a straight line behind the head.
        let backX = -cos(heading), backY = -sin(heading)
        spine = (0..<max(config.segmentCount, 2)).map { i in
            let distance = config.segmentSpacing * CGFloat(i)
            return CGPoint(x: start.x + backX * distance, y: start.y + backY * distance)
        }

        target = start
        target = randomTarget(in: bounds)
    }

    /// Advance the simulation by `rawDelta` seconds inside `bounds`.
    mutating func step(by rawDelta: Double, in bounds: CGRect) {
        let dt = min(max(rawDelta, 0), config.maxTimeStep)
        guard dt > 0 else { return }

        if pauseRemaining > 0 {
            pauseRemaining -= dt
            return
        }

        // Phase 4 step 2 round 7: on a ledge, only stop while facing along it. Stopping part way
        // through a U-turn left it facing into the screen; a bask then held it there with its body
        // hanging out toward the viewer, below the edge.
        let alongSurface = !levelWalking || abs(cos(heading)) > 0.85
        // Pick a new target on arrival, or if the screen changed size and
        // the old target is now out of reach. Sometimes stop for a look first.
        let area = walkableArea(in: bounds)
        if !waypoints.isEmpty {
            // On a route: head for the next waypoint; at the end, maybe stop for a look.
            if Self.distance(head, waypoints[0]) < config.waypointArrival {
                waypoints.removeFirst()
                if waypoints.isEmpty {
                    if alongSurface, Double.random(in: 0..<1, using: &rng) < config.pauseChance {
                        pauseRemaining = Double.random(in: config.pauseRange, using: &rng)
                    }
                    target = randomTarget(in: bounds)
                    if pauseRemaining > 0 { return }
                } else {
                    target = waypoints[0]
                }
            } else {
                target = waypoints[0]
            }
        } else if !area.contains(target) || Self.distance(head, target) < config.arrivalDistance {
            if area.contains(target), alongSurface, Double.random(in: 0..<1, using: &rng) < config.pauseChance {
                pauseRemaining = Double.random(in: config.pauseRange, using: &rng)
            }
            target = randomTarget(in: bounds)
            if pauseRemaining > 0 { return }
        }

        // Turn toward the target, no faster than the maximum turn rate.
        let desired = atan2(target.y - head.y, target.x - head.x)
        let turn = Self.normalizedAngle(desired - heading)
        let maxTurn = (waypoints.isEmpty ? config.maxTurnRate : config.routeTurnRate) * CGFloat(dt)
        heading = Self.normalizedAngle(heading + min(max(turn, -maxTurn), maxTurn))

        // Step forward, swaying side to side in time with the stride.
        let distanceMoved = config.walkSpeed * CGFloat(dt)
        let direction = heading + sin(stridePhase) * config.swayAmount
        let previousHead = head
        let newHead = CGPoint(
            x: min(max(head.x + cos(direction) * distanceMoved, bounds.minX), bounds.maxX),
            y: min(max(head.y + sin(direction) * distanceMoved, bounds.minY), bounds.maxY))
        spine[0] = newHead
        if levelWalking, let r = walkRangeX {
            // Never walk more than a few points past the ends of the walking stretch.
            spine[0].x = min(max(spine[0].x, r.lowerBound - 12), r.upperBound + 12)
        }
        if levelWalking, let lane = laneY {
            // Round 3: a ledge has almost no depth. The head may go a little way back from the
            // front edge (for turning round) but never in front of it: smaller y is further back
            // (drawn higher in the tilted side view), larger y is nearer the viewer (drawn lower,
            // which took the lizard down behind the Dock and off the screen).
            spine[0].y = min(max(spine[0].y, lane - config.ledgeDepth), lane + 3)
        }
        // Walking but not getting anywhere (held by a limit)? After a second, pick a new target.
        let progress = Self.distance(spine[0], previousHead)
        stuckTime = progress < distanceMoved * 0.3 ? stuckTime + dt : max(stuckTime - dt, 0)
        if stuckTime > 1.2 {
            stuckTime = 0
            unstuckCount += 1
            waypoints = []
            target = randomTarget(in: bounds)
        }
        stridePhase = (stridePhase + distanceMoved / config.strideLength * 2 * .pi)
            .truncatingRemainder(dividingBy: 2 * .pi)

        // Each spine point follows the one in front of it at a fixed spacing.
        for i in 1..<spine.count {
            let dx = spine[i].x - spine[i - 1].x
            let dy = spine[i].y - spine[i - 1].y
            let length = hypot(dx, dy)
            guard length > 0 else { continue }
            var ux = dx / length, uy = dy / length
            if let maxBend = config.maxBend, i >= 2 {
                // Direction the body runs back from the previous joint; keep this joint within
                // maxBend of it.
                let px = spine[i - 1].x - spine[i - 2].x, py = spine[i - 1].y - spine[i - 2].y
                let pl = hypot(px, py)
                if pl > 0 {
                    let back = atan2(py, px)
                    let bend = Self.normalizedAngle(atan2(uy, ux) - back)
                    if abs(bend) > maxBend {
                        let limited = back + (bend > 0 ? maxBend : -maxBend)
                        ux = cos(limited); uy = sin(limited)
                    }
                }
            }
            spine[i] = CGPoint(x: spine[i - 1].x + ux * config.segmentSpacing,
                               y: spine[i - 1].y + uy * config.segmentSpacing)
        }
    }

    // MARK: - Helpers

    private func walkableArea(in bounds: CGRect) -> CGRect {
        let inset = bounds.insetBy(dx: config.margin, dy: config.margin)
        return (inset.isNull || inset.isEmpty) ? bounds : inset
    }

    private mutating func randomTarget(in bounds: CGRect) -> CGPoint {
        let area = walkableArea(in: bounds)
        var candidate = head
        for _ in 0..<10 {
            candidate = CGPoint(x: CGFloat.random(in: area.minX...area.maxX, using: &rng),
                                y: CGFloat.random(in: area.minY...area.maxY, using: &rng))
            if levelWalking {
                candidate.y = min(max(laneY ?? head.y, area.minY), area.maxY)
                if let range = walkRangeX {
                    // Round 2b: always somewhere well away along the surface. A target picked
                    // right next to the head counted as "arrived" at once, over and over, and the
                    // lizard turned on the spot (walking in place on short surfaces).
                    candidate.x = Self.awayAlong(range, from: head.x, minimum: 60, using: &rng)
                }
            }
            if !obstacles.contains(where: { $0.insetBy(dx: -30, dy: -30).contains(candidate) }) { break }
        }
        return candidate
    }

    /// A random point of `range` at least `minimum` from `x` (the farther end if none is).
    static func awayAlong(_ range: ClosedRange<CGFloat>, from x: CGFloat, minimum: CGFloat,
                          using rng: inout SeededRandom) -> CGFloat {
        let below = range.lowerBound...max(range.lowerBound, x - minimum)
        let above = min(range.upperBound, x + minimum)...range.upperBound
        let belowLength = x - minimum > range.lowerBound ? below.upperBound - below.lowerBound : 0
        let aboveLength = x + minimum < range.upperBound ? above.upperBound - above.lowerBound : 0
        guard belowLength + aboveLength > 0 else {
            return abs(range.lowerBound - x) > abs(range.upperBound - x) ? range.lowerBound : range.upperBound
        }
        let pick = CGFloat.random(in: 0...(belowLength + aboveLength), using: &rng)
        return pick < belowLength ? below.lowerBound + pick : above.lowerBound + (pick - belowLength)
    }

    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }

    /// Wraps an angle into -π ... π.
    static func normalizedAngle(_ angle: CGFloat) -> CGFloat {
        var a = angle.truncatingRemainder(dividingBy: 2 * .pi)
        if a > .pi { a -= 2 * .pi } else if a < -.pi { a += 2 * .pi }
        return a
    }
}
