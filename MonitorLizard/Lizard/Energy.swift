//
//  Energy.swift
//  MonitorLizard
//
//  Phase 4 step 6: the energy setting, Calm (0) … Lively (1). The middle (0.5)
//  is the behaviour as tuned. It changes how busy the lizard is, never its
//  walking speed: calm stays put longer, stops more and for longer, basks
//  more and sleeps sooner and longer; lively moves around more, looks around
//  and does small actions more, and sleeps later and less.
//

import Foundation

nonisolated enum Energy {

    static let storageKey = "lizardEnergy"

    static var current: Double {
        UserDefaults.standard.object(forKey: storageKey) as? Double ?? 0.5
    }

    /// How much calmer than normal: 4 at Calm, 1 in the middle, 0.25 at Lively.
    /// Phase 6 step 5 (QA, developer): was 2…0.5, too subtle to notice. Now Calm rests and sleeps
    /// most of the time (and uses less battery), and Lively rarely stops.
    static func calmness(_ energy: Double) -> Double {
        pow(4, (0.5 - min(max(energy, 0), 1)) * 2)
    }

    /// Round 2: seconds of walking between stops along the way. Stops at targets alone were too
    /// rare: at the slow prowl, reaching a target can take a minute or more. Round 3 (developer):
    /// 45–90 s in the middle; calm about 32–64 s, lively about 64–127 s.
    /// Phase 6 step 1 (developer, 2026-12-15): more resting (it walked 92% of the time): 25–50 s in
    /// the middle; calm about 18–35 s, lively about 35–71 s.
    static func walkBetweenStops(_ energy: Double) -> ClosedRange<Double> {
        let k = calmness(energy).squareRoot()
        return (25 / k)...(50 / k)
    }

    /// Stop-and-rest settings for the walk.
    static func pauses(_ energy: Double) -> (chance: Double, range: ClosedRange<Double>) {
        let k = calmness(energy)
        let base = WanderSimulation.Config()
        let r = base.pauseRange
        return (min(base.pauseChance * k, 0.9), (r.lowerBound * k)...(r.upperBound * k))
    }

    /// The rest behaviour's chances and times for this energy (from the tuned defaults).
    static func restConfig(_ energy: Double, from tuned: RestBehaviour.Config = RestBehaviour.Config())
        -> RestBehaviour.Config {
        let k = calmness(energy)
        var c = tuned
        func scaled(_ d: [LizardView: Double], by f: Double) -> [LizardView: Double] { d.mapValues { $0 * f } }
        c.baskChance = scaled(tuned.baskChance, by: k)
        c.lookChance = scaled(tuned.lookChance, by: 1 / k.squareRoot())
        c.tripodChance = scaled(tuned.tripodChance, by: 1 / k)
        c.stretchChance = scaled(tuned.stretchChance, by: 1 / k)
        c.scratchChance = scaled(tuned.scratchChance, by: 1 / k)
        c.whipChance = scaled(tuned.whipChance, by: 1 / k)
        // Keep each view's total no higher than 95% (or the tuned total, if that's already
        // higher), so plain short stops still happen and the middle stays exactly as tuned.
        func sum(_ x: RestBehaviour.Config, _ view: LizardView) -> Double {
            [x.baskChance, x.lookChance, x.tripodChance, x.stretchChance, x.scratchChance, x.whipChance]
                .reduce(0) { $0 + ($1[view] ?? 0) }
        }
        for view in LizardView.allCases {
            let total = sum(c, view), limit = max(0.95, sum(tuned, view))
            guard total > limit else { continue }
            let f = limit / total
            c.baskChance[view] = c.baskChance[view].map { $0 * f }
            c.lookChance[view] = c.lookChance[view].map { $0 * f }
            c.tripodChance[view] = c.tripodChance[view].map { $0 * f }
            c.stretchChance[view] = c.stretchChance[view].map { $0 * f }
            c.scratchChance[view] = c.scratchChance[view].map { $0 * f }
            c.whipChance[view] = c.whipChance[view].map { $0 * f }
        }
        c.baskTime = (tuned.baskTime.lowerBound * k)...(tuned.baskTime.upperBound * k)
        // Sleepy sooner when calm, later when lively; sleeps longer when calm.
        // Round 3: lively sleeps too, just later (×1.4 rather than ×2).
        let sleepK = k.squareRoot()
        c.sleepAfter = (tuned.sleepAfter.lowerBound / sleepK)...(tuned.sleepAfter.upperBound / sleepK)
        c.sleepTime = (tuned.sleepTime.lowerBound * k)...(tuned.sleepTime.upperBound * k)
        return c
    }
}
