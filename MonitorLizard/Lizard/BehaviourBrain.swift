//
//  BehaviourBrain.swift
//  MonitorLizard
//
//  Phase 4 step 1: the lizard chooses where to go. It stays a while on the
//  wallpaper, a ledge or window side, or the glass, then picks somewhere new
//  (weighted at random). The animator carries the choice out with the moves
//  from Phase 3 (walk and roll onto a ledge, round the screen edge to the glass).
//

import Foundation

nonisolated struct BehaviourBrain {

    /// Test switch: choose about six times as often, to watch the choices quickly.
    static let fastKey = "lizardFastChoices"

    struct Config {
        /// How long it stays in each place (seconds) before choosing again.
        var stay: [LizardView: ClosedRange<Double>] = [.top: 45...120, .side: 60...180, .belly: 30...90]
        /// Where it goes next from each place, with weights.
        var next: [LizardView: [(LizardView, Double)]] = [
            .top:   [(.side, 0.7), (.belly, 0.3)],
            .side:  [(.top, 1)],          // a different ledge or side: via the wallpaper (or over a corner)
            .belly: [(.top, 0.6), (.side, 0.4)],
        ]
        /// Give up on a choice that hasn't happened in this long (nowhere to climb, say) and choose again.
        var giveUpAfter: Double = 45
        /// Divides the stay times (the "Fast choices" test switch).
        var speedUp: Double = 1
    }

    var config: Config
    /// Where the lizard should be heading. The animator compares it with where it is.
    private(set) var wanted: LizardView
    private var here: LizardView
    private var timeHere: Double = 0
    private var stayFor: Double = 0
    private var waiting: Double = 0
    private var rng: SeededRandom

    init(startingIn view: LizardView = .top, config: Config = Config(),
         seed: UInt64 = .random(in: .min ... .max)) {
        self.config = config
        self.wanted = view
        self.here = view
        self.rng = SeededRandom(seed: seed)
        self.stayFor = pickStay(for: view)
    }

    /// Call every frame. `current` = the view the lizard is in now; `isMoving` = a move between
    /// places (or a fall) is under way. Returns true when it has just made a new choice.
    @discardableResult
    /// `canLeave` false (basking, looking around): the stay keeps counting, but it doesn't leave
    /// until the activity is over.
    mutating func update(current: LizardView, isMoving: Bool, canLeave: Bool = true, deltaTime: Double) -> Bool {
        guard !isMoving else { return false }
        if current != here {
            // Arrived somewhere (where it chose, or where a fall left it): settle in.
            here = current
            timeHere = 0
            waiting = 0
            stayFor = pickStay(for: current)
            if wanted != current { wanted = current }   // a fall overrides the old plan
            return false
        }
        if wanted != current {
            // Still trying to get there (e.g. no ledge to climb yet).
            waiting += deltaTime
            if waiting > config.giveUpAfter {
                wanted = current
                waiting = 0
                timeHere = 0
                stayFor = pickStay(for: current)
            }
            return false
        }
        timeHere += deltaTime * config.speedUp
        guard timeHere >= stayFor, canLeave else { return false }
        wanted = pickNext(from: current)
        timeHere = 0
        waiting = 0
        stayFor = pickStay(for: current)
        return wanted != current
    }

    /// Phase 6 step 4: forget the plan just made and stay (the lizard is going to another display
    /// instead, which is still the wallpaper).
    mutating func stayHere() { wanted = here }

    /// Seconds left before choosing again (for the console).
    var secondsUntilNextChoice: Double { max(stayFor - timeHere, 0) / max(config.speedUp, 0.001) }

    private mutating func pickStay(for view: LizardView) -> Double {
        let range = config.stay[view] ?? 60...120
        return Double.random(in: range, using: &rng)
    }

    private mutating func pickNext(from view: LizardView) -> LizardView {
        let options = config.next[view] ?? [(.top, 1)]
        let total = options.reduce(0) { $0 + $1.1 }
        var r = Double.random(in: 0..<total, using: &rng)
        for (place, weight) in options {
            if r < weight { return place }
            r -= weight
        }
        return options.last!.0
    }
}
