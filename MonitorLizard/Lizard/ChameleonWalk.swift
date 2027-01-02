//
//  ChameleonWalk.swift
//  MonitorLizard
//
//  Version 2 step 5a: how the chameleon walks. Measured from a film the developer
//  chose: he rocks forward, slides back a quarter of the way, and goes forward
//  again, like a leaf in the wind, while diagonal pairs of feet take long, slow,
//  hovering steps.
//
//  ChameleonGait is the walk itself, worked out entirely from "strides done", so a
//  planted foot can't slide. ChameleonWalker walks him along a line, with rests,
//  and turns him round at the ends. Distances are points at 100% size.
//

import Foundation

nonisolated enum ChameleonGait {

    /// Seconds for one stride (each foot steps once; he rocks four times).
    static let strideTime = 8.2
    /// Each rock: this far forward, then this far back.
    static let rockForward = 16.0, rockBack = 5.0
    private static let forwardShare = 0.72              // of the rock's time
    private static let rockOffset = 0.3
    static var strideLength: Double { 4 * (rockForward - rockBack) }

    /// Twice a stride all four feet are down and he's between rocks: the moments to stop or turn.
    static let restPhases = [0.425, 0.925]

    enum Leg: Int, CaseIterable, Sendable { case frontLeft, frontRight, backLeft, backRight }

    struct Foot: Equatable, Sendable {
        var along: Double       // along the ground, ahead of the middle of the body when standing
        var left: Double        // to his left
        var lift: Double        // 0 planted … 1 highest
        var yaw: Double = 0     // turned relative to the body (radians, anticlockwise from above)
    }

    private struct Step { let lift: Double, land: Double, center: Double, left: Double }
    private static func step(_ leg: Leg) -> Step {
        switch leg {
        case .frontLeft:  Step(lift: 0.00, land: 0.27, center: 24, left: 11.9)
        case .backRight:  Step(lift: 0.12, land: 0.38, center: -16.4, left: -15.4)
        case .frontRight: Step(lift: 0.50, land: 0.77, center: 24, left: -11.9)
        case .backLeft:   Step(lift: 0.62, land: 0.88, center: -16.4, left: 15.4)
        }
    }

    static func ease(_ x: Double) -> Double { (1 - cos(.pi * min(max(x, 0), 1))) / 2 }
    static func smoother(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * t * (t * (6 * t - 15) + 10)
    }

    /// How far forward he is within the current rock, 0 (back) … 1 (front).
    static func rise(_ strides: Double) -> Double {
        let u = 4 * strides + rockOffset, part = u - u.rounded(.down)
        return part < forwardShare ? ease(part / forwardShare) : 1 - ease((part - forwardShare) / (1 - forwardShare))
    }

    /// How far the body has travelled.
    static func travel(_ strides: Double) -> Double {
        let u = 4 * strides + rockOffset, whole = u.rounded(.down), part = u - whole
        let within = part < forwardShare
            ? rockForward * ease(part / forwardShare)
            : rockForward - rockBack * ease((part - forwardShare) / (1 - forwardShare))
        return whole * (rockForward - rockBack) + within
    }

    /// Where a foot is, measured along the ground from where `travel` starts.
    static func footOnGround(_ leg: Leg, _ strides: Double) -> Foot {
        let s = step(leg)
        let n = (strides - s.lift).rounded(.down)
        let phase = strides - s.lift - n, air = s.land - s.lift
        // A planted foot sits midway between where the body is when it lands and when it next lifts.
        func spot(_ stride: Double) -> Double {
            s.center + (travel(stride + s.land) + travel(stride + 1 + s.lift)) / 2
        }
        guard phase < air else { return Foot(along: spot(n), left: s.left, lift: 0) }
        let q = phase / air
        return Foot(along: spot(n - 1) + (spot(n) - spot(n - 1)) * smoother((q - 0.12) / 0.8),
                    left: s.left, lift: pow(sin(.pi * q), 0.6))
    }

    /// The same, measured from the middle of the body.
    static func foot(_ leg: Leg, _ strides: Double) -> Foot {
        var f = footOnGround(leg, strides)
        f.along -= travel(strides)
        return f
    }

    // MARK: Turning round on the spot

    static let turnTime = 7.5
    private static let turnSteps = 6.0

    /// How far round the body is (radians, 0…π) at `progress` 0…1 through a turn.
    static func turnAngle(_ progress: Double) -> Double {
        let q = min(max(progress, 0), 1)
        return .pi * (0.6 * q + 0.4 * (3 * q * q - 2 * q * q * q))
    }

    /// A foot during a turn. The feet shuffle round in six small steps, diagonal pairs in turn, by
    /// way of an ordinary four-square stance, and end up as they began but facing the other way.
    /// - Parameter direction: +1 turns to his left, −1 to his right.
    static func turningFoot(_ leg: Leg, _ strides: Double, progress: Double, direction: Double) -> Foot {
        let start = foot(leg, strides), square = step(leg)
        let isFront = leg == .frontLeft || leg == .frontRight
        let neutral = (along: isFront ? 24.0 : -10.25, left: (isFront ? 13.5 : 17.4) * (square.left > 0 ? 1 : -1))
        let body = turnAngle(progress)
        func spot(_ n: Double) -> Foot {
            let own = n == 0 || n == turnSteps
            let along = own ? start.along : neutral.along, left = own ? start.left : neutral.left
            let a = direction * (n * .pi / turnSteps - body)
            return Foot(along: along * cos(a) - left * sin(a), left: along * sin(a) + left * cos(a), lift: 0, yaw: a)
        }
        let firstPair = leg == .frontLeft || leg == .backRight
        let clock = turnSteps * min(max(progress, 0), 1) - (firstPair ? 0 : 0.5)
        let n = min(max(clock.rounded(.down), 0), turnSteps - 1)
        let part = min(max((clock - n) / 0.5, 0), 1), e = smoother(part)
        let a = spot(n), b = spot(n + 1)
        return Foot(along: a.along + (b.along - a.along) * e, left: a.left + (b.left - a.left) * e,
                    lift: part > 0 && part < 1 ? pow(sin(.pi * part), 0.6) : 0, yaw: a.yaw + (b.yaw - a.yaw) * e)
    }
}

/// How he stands at one moment: what the model needs to pose him.
nonisolated struct ChameleonStance: Sendable {
    /// In `ChameleonGait.Leg` order, measured from the middle of the body.
    var feet: [ChameleonGait.Foot]
    /// Leaning to his left (+1) or right (−1).
    var sway: Double
    /// 0…1: how far up this rock has carried him.
    var rise: Double
}

nonisolated struct ChameleonWalker: Sendable {

    enum Activity: Equatable, Sendable {
        case walking
        case resting(for: Double, left: Double)
        case turning(Double)                            // 0…1
    }

    /// The middle of his body along the line.
    private(set) var x: Double
    /// +1 facing right, −1 facing left.
    private(set) var facing: Double
    private(set) var strides = ChameleonGait.restPhases[0]
    private(set) var activity = Activity.walking
    private var start: Double                           // where `travel` is measured from
    private var rng: SeededRandom

    /// How close the middle of his body may come to an end: nose or tail, and a little to spare.
    static let margin = 75.0
    /// Chance of a rest at each moment he could take one (about every four seconds).
    var restChance = 0.25
    var restTime = 2.0...5.0

    init(x: Double, facing: Double = 1, seed: UInt64 = .random(in: .min ... .max)) {
        self.x = x
        self.facing = facing < 0 ? -1 : 1
        rng = SeededRandom(seed: seed)
        start = x - self.facing * ChameleonGait.travel(strides)
    }

    /// Moves him along. `line` is the stretch he can walk on.
    mutating func update(by seconds: Double, on line: ClosedRange<Double>) {
        // The line changed under him (the Dock, a display): step him back onto it.
        let lowest = line.lowerBound + Self.margin, highest = line.upperBound - Self.margin
        if lowest <= highest, x < lowest - 20 || x > highest + 20 { move(to: min(max(x, lowest), highest)) }

        switch activity {
        case .walking:
            let whole = strides.rounded(.down)
            let stop = (ChameleonGait.restPhases.map { whole + $0 } + [whole + 1 + ChameleonGait.restPhases[0]])
                .first { $0 > strides + 1e-9 } ?? strides
            strides += seconds / ChameleonGait.strideTime
            // (Within a hair counts as there: otherwise rounding could make him miss the stop
            // altogether, and walk on past the end of the line.)
            if strides > stop - 1e-6 { strides = stop }
            x = start + facing * ChameleonGait.travel(strides)
            if strides == stop { choose(line) }
        case .resting(let total, let left):
            activity = left > seconds ? .resting(for: total, left: left - seconds) : .walking
            if activity == .walking { choose(line, mayRest: false) }
        case .turning(let progress):
            let next = progress + seconds / ChameleonGait.turnTime
            guard next >= 1 else { activity = .turning(next); return }
            facing = -facing
            start = x - facing * ChameleonGait.travel(strides)
            activity = .walking
        }
    }

    /// Between steps: turn round if there's no room for the next one, otherwise rest or walk on.
    private mutating func choose(_ line: ClosedRange<Double>, mayRest: Bool = true) {
        let room = facing > 0 ? line.upperBound - x : x - line.lowerBound
        let behind = facing > 0 ? x - line.lowerBound : line.upperBound - x
        let needed = Self.margin + ChameleonGait.strideLength / 2
        if room < needed {
            // Nowhere to go either way (a very short line): just stay.
            activity = behind < needed ? .resting(for: 5, left: 5) : .turning(0)
        } else if mayRest, Double.random(in: 0..<1, using: &rng) < restChance {
            let time = Double.random(in: restTime, using: &rng)
            activity = .resting(for: time, left: time)
        } else {
            activity = .walking
        }
    }

    mutating func move(to newX: Double) {
        start += newX - x
        x = newX
    }

    /// Resting, he still sways a little on his feet.
    private var idleLean: Double {
        guard case .resting(let total, let left) = activity else { return 0 }
        let done = total - left
        return 1.5 * sin(2 * .pi * done / 3.4) * min(done, left, 1)
    }

    /// Where to draw the middle of his body.
    var bodyX: Double { x + facing * idleLean }

    /// How far he has turned from facing right (radians, anticlockwise from above). Turning, he
    /// always swings his head past the viewer.
    var heading: Double {
        let base = facing > 0 ? 0 : Double.pi
        guard case .turning(let progress) = activity else { return base }
        return base + turnDirection * ChameleonGait.turnAngle(progress)
    }
    private var turnDirection: Double { facing > 0 ? -1 : 1 }

    var stance: ChameleonStance {
        let feet = ChameleonGait.Leg.allCases.map { leg in
            if case .turning(let progress) = activity {
                return ChameleonGait.turningFoot(leg, strides, progress: progress, direction: turnDirection)
            }
            var foot = ChameleonGait.foot(leg, strides)
            foot.along -= idleLean
            return foot
        }
        return ChameleonStance(feet: feet, sway: sin(2 * .pi * (strides - 0.05)), rise: ChameleonGait.rise(strides))
    }
}
