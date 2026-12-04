//
//  RestBehaviour.swift
//  MonitorLizard
//
//  Phase 4 step 2: what the lizard does when it stops. Most stops are a short
//  pause, as before. Some become a bask (belly pressed down, legs sprawled out,
//  still breathing) or a look around (head and neck raised, slowly scanning).
//  The animator holds the walk still until the activity has finished and the
//  lizard has eased back into its walking posture.
//

import CoreGraphics

nonisolated struct RestBehaviour {

    enum Activity: Equatable { case none, bask, lookAround }

    /// Test picker "Rests (test)": "normal", "bask" (every stop is a bask) or "look" (every stop
    /// is a look around). Not on the glass either way.
    static let testKey = "lizardRestTest"

    struct Config {
        /// Chance that a stop becomes a bask / a look around, by view. Not on the glass
        /// (developer, 2026-12-01: a head lift hardly shows in belly view).
        var baskChance: [LizardView: Double] = [.side: 0.35, .top: 0.15]
        var lookChance: [LizardView: Double] = [.side: 0.35, .top: 0.3]
        var baskTime: ClosedRange<Double> = 25...60          // seconds
        var lookTime: ClosedRange<Double> = 5...9
        var settleTime = 1.6        // seconds to sink into a bask, or push back up out of it
        var liftTime = 0.9          // seconds to raise or lower the head
        var scanRange: CGFloat = 0.6        // radians each way while looking around
        var scanPeriod = 7.0                // seconds for one slow sweep left and right
    }

    var config: Config
    private(set) var activity = Activity.none
    /// 0 = walking posture, 1 = flat out basking (eased).
    private(set) var bask: CGFloat = 0
    /// 0 = head streamlined, 1 = raised to look around (eased).
    private(set) var lift: CGFloat = 0
    /// Sideways turn of the head while looking around, radians (+ = to the lizard's left).
    private(set) var scan: CGFloat = 0
    private var remaining: Double = 0
    private var scanTime: Double = 0
    private var rng: SeededRandom

    init(config: Config = Config(), seed: UInt64 = .random(in: .min ... .max)) {
        self.config = config
        rng = SeededRandom(seed: seed)
    }

    /// True while an activity is under way or the lizard is still easing out of one:
    /// the walk must wait.
    var holdsStill: Bool { activity != .none || bask > 0.03 || lift > 0.03 }

    /// True when nothing is changing (no need to redraw for this).
    var isSettled: Bool {
        let baskSettled = bask == 0 || (activity == .bask && bask == 1)
        return baskSettled && lift == 0
    }

    /// The lizard has just stopped walking in `view`. Maybe start a bask or a look around.
    /// Returns true if it did (the animator then holds the walk until `holdsStill` is false).
    mutating func lizardStopped(in view: LizardView) -> Bool {
        guard activity == .none else { return true }
        let r = Double.random(in: 0..<1, using: &rng)
        let baskP = config.baskChance[view] ?? 0
        let lookP = config.lookChance[view] ?? 0
        if r < baskP {
            activity = .bask
            remaining = Double.random(in: config.baskTime, using: &rng)
        } else if r < baskP + lookP {
            activity = .lookAround
            remaining = Double.random(in: config.lookTime, using: &rng)
            scanTime = Double.random(in: 0..<config.scanPeriod, using: &rng)
        } else {
            return false
        }
        return true
    }

    /// Stop whatever it's doing (a move or a fall has started); it eases back out.
    mutating func cancel() {
        activity = .none
        remaining = 0
    }

    mutating func update(deltaTime rawDelta: Double) {
        let dt = min(max(rawDelta, 0), 0.1)
        if activity != .none {
            remaining -= dt
            if remaining <= 0 { activity = .none }
        }
        bask = Self.approach(bask, activity == .bask ? 1 : 0, step: CGFloat(dt / config.settleTime))
        lift = Self.approach(lift, activity == .lookAround ? 1 : 0, step: CGFloat(dt / config.liftTime))
        if lift > 0 {
            scanTime += dt
            let p = scanTime / config.scanPeriod * 2 * .pi
            // A slow sweep with a little irregularity, so it doesn't look mechanical.
            scan = config.scanRange * CGFloat(sin(p) * 0.8 + sin(p * 2.3 + 1) * 0.2) * Self.eased(lift)
        } else {
            scan = 0
        }
    }

    /// Smoothstep of a 0…1 amount (what the renderer uses).
    static func eased(_ x: CGFloat) -> CGFloat {
        let u = min(max(x, 0), 1)
        return u * u * (3 - 2 * u)
    }

    private static func approach(_ value: CGFloat, _ target: CGFloat, step: CGFloat) -> CGFloat {
        value < target ? min(value + step, target) : max(value - step, target)
    }
}
