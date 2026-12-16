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

    enum Activity: Equatable { case none, bask, lookAround, sleep, startle, tripod, tailWhip, stretch, scratch }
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
        var baskChance: [LizardView: Double] = [.side: 0.30, .top: 0.25]   // round 3: side was 0.35; Phase 6: top was 0.15
        var lookChance: [LizardView: Double] = [.side: 0.25, .top: 0.25]   // (side 0.35, top 0.3)
        var baskTime: ClosedRange<Double> = 25...60          // seconds
        var lookTime: ClosedRange<Double> = 5...9
        var settleTime = 1.6        // seconds to sink into a bask, or push back up out of it
        var liftTime = 0.9          // seconds to raise or lower the head
        var scanRange: CGFloat = 0.6        // radians each way while looking around
        var scanPeriod = 7.0                // seconds for one slow sweep left and right
        // Phase 4 step 3: sleep (developer: curled up only; wallpaper and top edges only).
        var sleepAfter: ClosedRange<Double> = 360...720     // awake this long (s) before it gets sleepy (round 3: was 480…1200)
        var sleepChance = 0.6                               // then, chance at each stop where it may sleep
        var sleepTime: ClosedRange<Double> = 180...480      // asleep (s)
        var stretchTime = 2.5                               // the waking stretch
        var straightenTime = 3.0                            // seconds to stretch out straight (round 3)
        /// Test picker "Always sleep": every stop where it may sleep becomes a sleep.
        var forceSleep = false
        // Phase 4 step 5: small actions. Chances per stop, by view. Tripod, stretch and scratch need
        // level ground (wallpaper or a top edge); the tail whip works on window sides too.
        var tripodChance: [LizardView: Double] = [.side: 0.10, .top: 0.10]
        var stretchChance: [LizardView: Double] = [.side: 0.07, .top: 0.07]
        var scratchChance: [LizardView: Double] = [.side: 0.15, .top: 0.20]   // round 3: more (was 0.10 / 0.12)
        var whipChance: [LizardView: Double] = [.side: 0.08, .top: 0.08]
        var tripodTime: ClosedRange<Double> = 4...7     // up on its hind legs, looking round
        var riseTime = 1.0                              // seconds to rear up or come down
        var whipTime = 3.0                              // round 3: a tail wag, like walking (was 1.6)
        var stretchTime2 = 2.0                          // held up and stretched
        var scratchStrokes = 12...20                    // round 3 (developer): longer still (was 8…12, 4…6)
        var strokeTime = 0.7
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
    /// Phase 4 step 5: 0 = on all fours, 1 = reared up on its hind legs and tail (raw; ease to draw).
    private(set) var rear: CGFloat = 0
    /// Phase 4 step 5: 0 = walking crouch, 1 = standing tall, stretched (raw).
    private(set) var stand: CGFloat = 0
    /// Phase 4 step 5: tail lash, −1…1 (sideways, at the tail base).
    private(set) var whip: CGFloat = 0
    /// Round 3: the wag as a wave running down the tail (like walking): its phase (radians)
    /// and strength (0…1, easing in and out).
    private(set) var whipPhase: CGFloat = 0
    private(set) var whipStrength: CGFloat = 0
    /// Phase 4 step 5: the front foot scratching (gait leg index 0 or 1), and its offset now:
    /// forward along the body (points) and lift (points).
    private(set) var scratchLeg: Int?
    private(set) var scratchForward: CGFloat = 0
    private(set) var scratchLift: CGFloat = 0
    private var elapsed: Double = 0
    private var strokes = 4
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
    var holdsStill: Bool {
        activity != .none || bask > 0.03 || lift > 0.03 || straight > 0.01 || rear > 0.01 || stand > 0.01
    }

    /// Phase 4 step 4: clicked while basking or asleep: jolts up, head jerked high, for a moment
    /// (then the animator sends it hurrying off).
    mutating func startle() {
        if activity == .sleep { wokeUp() }
        activity = .startle
        remaining = 0.35
        quick = true
    }
    /// Phase 5 step 3 (Reduce Motion): lie down and sleep now, wherever it is, until `wakeFromSleep()`.
    mutating func sleepNow() {
        endSmallActions()
        activity = .sleep
        stage = .down
        remaining = .greatestFiniteMagnitude
    }
    /// Ends an open-ended sleep: it wakes with its stretch as usual.
    mutating func wakeFromSleep() {
        guard activity == .sleep, stage == .down else { return }
        remaining = 0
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
        let busy = activity == .tripod || activity == .tailWhip || activity == .stretch || activity == .scratch
        return baskSettled && lift == 0 && straightSettled && rear == 0 && stand == 0 && !busy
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
            // Phase 4 step 5: small actions (`canSleep` = level ground).
            var edge = baskP + lookP
            let ground = canSleep ? 1.0 : 0.0
            let tripodP = (config.tripodChance[view] ?? 0) * ground
            let stretchP = (config.stretchChance[view] ?? 0) * ground
            let scratchP = (config.scratchChance[view] ?? 0) * ground
            let whipP = config.whipChance[view] ?? 0
            elapsed = 0
            if r < edge + tripodP {
                activity = .tripod
                remaining = Double.random(in: config.tripodTime, using: &rng)
                scanTime = Double.random(in: 0..<config.scanPeriod, using: &rng)
                return true
            }
            edge += tripodP
            if r < edge + stretchP {
                activity = .stretch
                remaining = config.stretchTime2
                return true
            }
            edge += stretchP
            if r < edge + scratchP {
                activity = .scratch
                strokes = Int.random(in: config.scratchStrokes, using: &rng)
                scratchLeg = Bool.random(using: &rng) ? 0 : 1
                return true
            }
            edge += scratchP
            if r < edge + whipP {
                activity = .tailWhip
                return true
            }
            return false
        }
        return true
    }

    /// Stop whatever it's doing (a move or a fall has started); it eases back out.
    mutating func cancel() {
        if activity == .sleep { wokeUp() }
        activity = .none
        remaining = 0
        endSmallActions()
    }

    private mutating func endSmallActions() {
        whip = 0
        whipStrength = 0
        scratchLeg = nil
        scratchForward = 0
        scratchLift = 0
    }

    mutating func update(deltaTime rawDelta: Double) {
        let dt = min(max(rawDelta, 0), 0.1)
        var baskTarget: CGFloat = 0, liftTarget: CGFloat = 0, straightTarget: CGFloat = 0
        var rearTarget: CGFloat = 0, standTarget: CGFloat = 0
        switch activity {
        case .tripod:
            awake += dt
            rearTarget = 1
            if rear >= 1 { remaining -= dt }
            if remaining <= 0 { activity = .none }
        case .stretch:
            // Stands tall, head and neck raised, front feet reaching forward (see the animator).
            awake += dt
            standTarget = 1
            liftTarget = 1
            if stand >= 1 { remaining -= dt }
            if remaining <= 0 { activity = .none }
        case .tailWhip:
            awake += dt
            elapsed += dt
            if elapsed >= config.whipTime {
                activity = .none
                whip = 0
                whipStrength = 0
            } else {
                whipPhase = CGFloat(2 * .pi * 1.2 * elapsed)
                whipStrength = CGFloat(sin(.pi * elapsed / config.whipTime))
                whip = sin(whipPhase) * whipStrength
            }
        case .scratch:
            // A front foot reaches forward a little, comes down and drags back, scraping the ground.
            awake += dt
            elapsed += dt
            let total = Double(strokes) * config.strokeTime
            if elapsed >= total {
                activity = .none
                endSmallActions()
            } else {
                let u = elapsed.truncatingRemainder(dividingBy: config.strokeTime) / config.strokeTime
                let fade = CGFloat(min(elapsed / 0.3, (total - elapsed) / 0.3, 1))
                if u < 0.35 {
                    let v = u / 0.35
                    scratchForward = CGFloat(-2 + 7 * v * v * (3 - 2 * v)) * fade
                    scratchLift = CGFloat(2.5 * sin(.pi * v)) * fade
                } else {
                    let v = (u - 0.35) / 0.65
                    scratchForward = CGFloat(5 - 7 * v) * fade
                    scratchLift = 0
                }
            }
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
        rear = Self.approach(rear, rearTarget, step: CGFloat(dt * speed / config.riseTime))
        stand = Self.approach(stand, standTarget, step: CGFloat(dt * speed / 0.8))
        if quick, activity == .none, bask == 0, lift == 0, straight == 0 { quick = false }
        if lift > 0 || rear > 0, activity == .lookAround || activity == .tripod || scan != 0 {
            scanTime += dt
            let p = scanTime / config.scanPeriod * 2 * .pi
            // A slow sweep with a little irregularity, so it doesn't look mechanical.
            scan = config.scanRange * CGFloat(sin(p) * 0.8 + sin(p * 2.3 + 1) * 0.2) * Self.eased(max(lift, rear))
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
