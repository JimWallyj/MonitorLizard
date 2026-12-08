//
//  EnergyTests.swift
//  MonitorLizardTests
//
//  Phase 4 step 6: the energy setting.
//

import Testing
@testable import MonitorLizard

struct EnergyTests {

    private func total(_ c: RestBehaviour.Config, _ view: LizardView) -> Double {
        [c.baskChance, c.lookChance, c.tripodChance, c.stretchChance, c.scratchChance, c.whipChance]
            .reduce(0) { $0 + ($1[view] ?? 0) }
    }

    @Test func middleIsTheTunedBehaviour() {
        let tuned = RestBehaviour.Config(), c = Energy.restConfig(0.5)
        #expect(c.baskChance == tuned.baskChance && c.lookChance == tuned.lookChance)
        #expect(c.scratchChance == tuned.scratchChance && c.sleepAfter == tuned.sleepAfter)
        let p = Energy.pauses(0.5)
        #expect(p.chance == WanderSimulation.Config().pauseChance && p.range == WanderSimulation.Config().pauseRange)
    }

    @Test func calmBasksMoreAndSleepsSooner() {
        let calm = Energy.restConfig(0), tuned = RestBehaviour.Config()
        #expect(calm.baskChance[.top]! > tuned.baskChance[.top]!)
        #expect(calm.sleepAfter.upperBound < tuned.sleepAfter.upperBound)
        #expect(calm.sleepTime.lowerBound > tuned.sleepTime.lowerBound)
        #expect(Energy.pauses(0).chance > Energy.pauses(0.5).chance)
    }

    @Test func livelyDoesMoreAndSleepsLater() {
        let lively = Energy.restConfig(1), tuned = RestBehaviour.Config()
        #expect(lively.scratchChance[.top]! > tuned.scratchChance[.top]!)
        #expect(lively.baskChance[.top]! < tuned.baskChance[.top]!)
        #expect(lively.sleepAfter.lowerBound > tuned.sleepAfter.lowerBound)
        #expect(Energy.pauses(1).chance < Energy.pauses(0.5).chance)
    }

    @Test func plainStopsStillHappenAtEitherEnd() {
        for e in [0.0, 1.0] {
            let c = Energy.restConfig(e)
            for view in LizardView.allCases {
                #expect(total(c, view) <= max(0.9501, total(RestBehaviour.Config(), view) + 0.0001))
            }
        }
    }

    @Test func calmStopsMoreOftenThanLively() {
        #expect(Energy.walkBetweenStops(0.5) == 45...90)
        #expect(Energy.walkBetweenStops(0).lowerBound < Energy.walkBetweenStops(1).lowerBound)
    }
}
