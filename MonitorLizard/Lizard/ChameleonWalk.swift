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

    static let turnTime = 9.0
    /// From the middle of the body to the hips and the shoulders, and the lengths of the back between
    /// them: hips – Spine1 – Spine2 – Spine3 – shoulders (measured from the model).
    private static let hipsAlong = -24.6, shouldersAlong = 22.5
    private static let back = [11.3, 11.3, 10.2, 14.3]

    /// The shape of his body part way through a turn. Like the monitor lizard's, it flows: the head
    /// leads, the shoulders follow, then the hips, and the tail last, so he curves into a C.
    struct TurnShape: Sendable {
        /// How far round each part is (radians, anticlockwise from above) from where he faced at first.
        var head = 0.0, shoulders = 0.0, hips = 0.0, tail = 0.0
        /// Where hips and shoulders are on the ground: ahead of the turning point and to its left, as
        /// he faced at first.
        var hipsPlace = Place(), shouldersPlace = Place()
    }
    struct Place: Equatable, Sendable {
        var along = 0.0, left = 0.0
        func turned(by a: Double) -> Place {
            Place(along: along * cos(a) - left * sin(a), left: along * sin(a) + left * cos(a))
        }
        static func + (a: Place, b: Place) -> Place { Place(along: a.along + b.along, left: a.left + b.left) }
        static func - (a: Place, b: Place) -> Place { Place(along: a.along - b.along, left: a.left - b.left) }
    }

    /// - Parameter direction: +1 turns to his left, −1 to his right.
    static func turnShape(_ progress: Double, direction: Double) -> TurnShape {
        // Each part makes the same half turn, over two thirds of the time, starting a little later
        // the further back it is.
        func angle(startingAt start: Double) -> Double {
            let t = min(max((progress - start) / 0.66, 0), 1)
            return direction * .pi * t * t * (3 - 2 * t)
        }
        var shape = TurnShape()
        shape.head = angle(startingAt: 0)
        shape.shoulders = angle(startingAt: 0.10)
        shape.hips = angle(startingAt: 0.22)
        shape.tail = angle(startingAt: 0.34)
        // Follow the curved back from hips to shoulders, and keep its middle on the turning point.
        var reach = Place()
        for (i, length) in back.enumerated() {
            let a = shape.hips + (shape.shoulders - shape.hips) * Double(i) / 3
            reach = reach + Place(along: length).turned(by: a)
        }
        let share = -hipsAlong / back.reduce(0, +)
        shape.hipsPlace = Place(along: -reach.along * share, left: -reach.left * share)
        shape.shouldersPlace = shape.hipsPlace + reach
        return shape
    }

    /// The steps a foot takes during a turn: when it lifts (progress 0…1). Each is a real stride that
    /// carries him round, two or three to a foot, and diagonal pairs step together as in the walk. The
    /// order was chosen so that every step covers ground and no leg is overstretched or doubled up.
    private static func turnLifts(_ leg: Leg, toTheLeft: Bool) -> [Double] {
        let beats: [Double]
        switch leg {
        case .frontLeft:  beats = [0, 2, 4]
        case .frontRight: beats = [1, 3]
        case .backLeft:   beats = toTheLeft ? [1, 3, 5] : [1, 3]
        case .backRight:  beats = toTheLeft ? [2, 4] : [0, 2]
        }
        return beats.map { 0.12 + 0.135 * $0 }
    }
    /// How long a foot is in the air, as a share of the turn.
    private static let turnAir = 0.13

    /// A foot during a turn, seen from the hips. Front feet keep up with the shoulders and back feet
    /// with the hips, and they end up as they began but facing the other way.
    static func turningFoot(_ leg: Leg, _ strides: Double, progress: Double, direction: Double) -> Foot {
        // At his other resting moment everything is the mirror image, so the steps are too.
        var pattern = leg, toTheLeft = direction > 0
        if strides - strides.rounded(.down) > 0.67 {
            toTheLeft.toggle()
            switch leg {
            case .frontLeft:  pattern = .frontRight
            case .frontRight: pattern = .frontLeft
            case .backLeft:   pattern = .backRight
            case .backRight:  pattern = .backLeft
            }
        }
        let lifts = turnLifts(pattern, toTheLeft: toTheLeft)
        let start = foot(leg, strides), side: Double = step(leg).left > 0 ? 1 : -1
        let isFront = leg == .frontLeft || leg == .frontRight
        let own = Place(along: start.along, left: start.left)
        let square = isFront ? Place(along: 24, left: 13.5 * side) : Place(along: -10.25, left: 17.4 * side)
        let joint = Place(along: isFront ? shouldersAlong : hipsAlong)

        // Where the foot stands after n steps: right for the middle of the time it stands there.
        func spot(_ n: Int) -> (place: Place, angle: Double) {
            let atEnd = n == 0 || n == lifts.count
            let time = n == 0 ? 0 : n == lifts.count ? 1 : (lifts[n - 1] + turnAir + lifts[n]) / 2
            let shape = turnShape(time, direction: direction)
            let angle = isFront ? shape.shoulders : shape.hips
            let from = isFront ? shape.shouldersPlace : shape.hipsPlace
            return (from + ((atEnd ? own : square) - joint).turned(by: angle), angle)
        }
        let body = turnShape(progress, direction: direction)
        func seen(_ place: Place) -> Place { (place - body.hipsPlace).turned(by: -body.hips) }

        let done = lifts.filter { progress >= $0 + turnAir }.count
        let a = spot(done)
        guard done < lifts.count, progress > lifts[done] else {
            let place = seen(a.place)
            return Foot(along: place.along + hipsAlong, left: place.left, lift: 0, yaw: a.angle - body.hips)
        }

        // In the air: on its way to the next spot, swinging a little wide of the body.
        let b = spot(done + 1), part = min((progress - lifts[done]) / turnAir, 1), e = smoother(part)
        let wide = Place(left: (isFront ? 3 : 4) * sin(.pi * part) * side).turned(by: isFront ? body.shoulders : body.hips)
        var place = seen(Place(along: a.place.along + (b.place.along - a.place.along) * e + wide.along,
                               left: a.place.left + (b.place.left - a.place.left) * e + wide.left))
        let lift = 0.75 * pow(sin(.pi * part), 0.6)
        if !isFront {
            // A back foot swings round the hip joint, not under it, or the leg would have to double up.
            // (The joint is 6.2 pt out to the side and 8.6 pt above a planted ankle.)
            let along = place.along - 0.4, out = (place.left - 6.2 * side) * side, above = 8.6 - 9.2 * lift
            let clear = min(1, lift / 0.45) * max(14.5 * 14.5 - above * above, 0).squareRoot()
            if along * along + out * out < clear * clear {
                place.left = (max(clear * clear - along * along, 0).squareRoot() + 6.2) * side
            }
        }
        return Foot(along: place.along + hipsAlong, left: place.left, lift: lift,
                    yaw: a.angle + (b.angle - a.angle) * e - body.hips)
    }

    /// How far the body, drawn straight from the hips, would be from the turning point.
    static func turnOffset(_ shape: TurnShape) -> Place {
        shape.hipsPlace - Place(along: hipsAlong).turned(by: shape.hips)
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
    /// Turning round: how far the shoulders, head and tail are turned from the hips (radians,
    /// anticlockwise from above).
    var shoulders = 0.0, head = 0.0, tail = 0.0
    /// Turning round: how far to shift him to the right, and away from the viewer (points).
    var shiftRight = 0.0, shiftAway = 0.0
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

    /// How far his hips are turned from facing right (radians, anticlockwise from above). Turning, he
    /// always swings his head past the viewer.
    var heading: Double {
        let base = facing > 0 ? 0 : Double.pi
        guard case .turning(let progress) = activity else { return base }
        return base + ChameleonGait.turnShape(progress, direction: turnDirection).hips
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
        var stance = ChameleonStance(feet: feet, sway: sin(2 * .pi * (strides - 0.05)), rise: ChameleonGait.rise(strides))
        if case .turning(let progress) = activity {
            let shape = ChameleonGait.turnShape(progress, direction: turnDirection)
            stance.shoulders = shape.shoulders - shape.hips
            stance.head = shape.head - shape.hips
            stance.tail = shape.tail - shape.hips
            let offset = ChameleonGait.turnOffset(shape)
            stance.shiftRight = facing * offset.along
            stance.shiftAway = facing * offset.left
        }
        return stance
    }
}
