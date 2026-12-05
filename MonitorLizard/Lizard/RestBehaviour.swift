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

    enum Activity: Equatable { case none, bask, lookAround, sleep, startle }
    /// Phase 4 step 3: asleep, then a stretch before walking on. (Round 2, developer: no curled
    /// pose: the stiff body didn't curl naturally. Sleep is the bask pose held longer, with slow
    /// breathing and no tongue.)
    enum SleepStage: Equatable { case down, stretching }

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
        // Phase 4 step 3: sleep (developer: curled up only; wallpaper and top edges only).
        var sleepAfter: ClosedRange<Double> = 480...1200    // awake this long (s) before it gets sleepy
        var sleepChance = 0.6                               // then, chance at each stop where it may sleep
        var sleepTime: ClosedRange<Double> = 180...480      // asleep (s)
        var stretchTime = 2.5                               // the waking stretch
        var straightenTime = 3.0                            // seconds to stretch out straight (round 3)
        /// Test picker "Always sleep": every stop where it may sleep becomes a sleep.
        var forceSleep = false
    }

    var config: Config
    private(set) var activity = Activity.none
    /// 0 = walking posture, 1 = flat out basking (eased).
    private(set) var bask: CGFloat = 0
    /// 0 = head streamlined, 1 = raised to look around (eased).
    private(set) var lift: CGFloat = 0
    /// Sideways turn of the head while looking around, radians (+ = to the lizard's left).
    private(set) var scan: CGFloat = 0
    private(set) var stage = SleepStage.down
    /// Round 3: 0 = as it stopped, 1 = stretched out straight, tail and all (asleep).
    private(set) var straight: CGFloat = 0
    private var remaining: Double = 0
    private var scanTime: Double = 0
    private var awake: Double = 0
    private var sleepAfter: Double = 600
    private var rng: SeededRandom

    init(config: Config = Config(), seed: UInt64 = .random(in: .min ... .max)) {
        self.config = config
        rng = SeededRandom(seed: seed)
        sleepAfter = Double.random(in: config.sleepAfter, using: &rng)
    }

    /// Fast asleep (lying flat, not yet waking): slow breathing, no tongue, few redraws.
    var isAsleep: Bool { activity == .sleep && stage == .down && bask >= 1 && straight >= 1 }

    /// True while an activity is under way or the lizard is still easing out of one:
    /// the walk must wait.
    var holdsStill: Bool { activity != .none || bask > 0.03 || lift > 0.03 || straight > 0.01 }

    /// Phase 4 step 4: clicked while basking or asleep: jolts up, head jerked high, for a moment
    /// (then the animator sends it hurrying off).
    mutating func startle() {
        if activity == .sleep { wokeUp() }
        activity = .startle
        remaining = 0.35
        quick = true
    }
    /// Clicked while resting or looking around: just stop looking around.
    mutating func interrupt() {
        if activity == .lookAround { activity = .none; remaining = 0 }
    }
    private var quick = false

    /// True when nothing is changing (no need to redraw for this).
    var isSettled: Bool {
        let lying = activity == .bask || (activity == .sleep && stage == .down)
        let baskSettled = bask == 0 || (lying && bask == 1)
        let straightSettled = straight == 0 || (lying && straight == 1)
        return baskSettled && lift == 0 && straightSettled
    }

    /// The lizard has just stopped walking in `view`. Maybe start a bask or a look around.
    /// Returns true if it did (the animator then holds the walk until `holdsStill` is false).
    /// `canSleep`: on the wallpaper or a top edge (not a window side or the glass).
    mutating func lizardStopped(in view: LizardView, canSleep: Bool = false) -> Bool {
        guard activity == .none else { return true }
        if canSleep, config.forceSleep
            || (awake >= sleepAfter && Double.random(in: 0..<1, using: &rng) < config.sleepChance) {
            activity = .sleep
            stage = .down
            remaining = Double.random(in: config.sleepTime, using: &rng)
            return true
        }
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
        if activity == .sleep { wokeUp() }
        activity = .none
        remaining = 0
    }

    mutating func update(deltaTime rawDelta: Double) {
        let dt = min(max(rawDelta, 0), 0.1)
        var baskTarget: CGFloat = 0, liftTarget: CGFloat = 0, straightTarget: CGFloat = 0
        switch activity {
        case .none:
            awake += dt
        case .bask, .lookAround:
            awake += dt
            baskTarget = activity == .bask ? 1 : 0
            liftTarget = activity == .lookAround ? 1 : 0
            remaining -= dt
            if remaining <= 0 { activity = .none }
        case .startle:
            liftTarget = 1
            remaining -= dt
            if remaining <= 0 { activity = .none }
        case .sleep:
            switch stage {
            case .down:
                // Drowse: settle flat (the bask pose), then sleep.
                baskTarget = 1
                straightTarget = 1
                if bask >= 1 && straight >= 1 { remaining -= dt }
                if remaining <= 0 { stage = .stretching; remaining = config.stretchTime }
            case .stretching:
                // Push up off the ground, head and neck raised high.
                liftTarget = 1
                remaining -= dt
                if remaining <= 0 {
                    activity = .none
                    wokeUp()
                }
            }
        }
        // A startle is quick: up and back down in a fraction of a second.
        let speed = quick ? 6.0 : 1.0
        bask = Self.approach(bask, baskTarget, step: CGFloat(dt * speed / config.settleTime))
        lift = Self.approach(lift, liftTarget, step: CGFloat(dt * speed / config.liftTime))
        straight = Self.approach(straight, straightTarget, step: CGFloat(dt * speed / config.straightenTime))
        if quick, activity == .none, bask == 0, lift == 0, straight == 0 { quick = false }
        if lift > 0, activity == .lookAround || scan != 0 {
            scanTime += dt
            let p = scanTime / config.scanPeriod * 2 * .pi
            // A slow sweep with a little irregularity, so it doesn't look mechanical.
            scan = config.scanRange * CGFloat(sin(p) * 0.8 + sin(p * 2.3 + 1) * 0.2) * Self.eased(lift)
        } else {
            scan = 0
        }
    }

    private mutating func wokeUp() {
        awake = 0
        sleepAfter = Double.random(in: config.sleepAfter, using: &rng)
        stage = .down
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
