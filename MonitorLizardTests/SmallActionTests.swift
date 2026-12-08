//
//  SmallActionTests.swift
//  MonitorLizardTests
//
//  Phase 4 step 5: rearing up, stretching, scratching the ground, tail lash.
//

import CoreGraphics
import Testing
@testable import MonitorLizard

struct SmallActionTests {

    private func only(_ set: (inout RestBehaviour.Config) -> Void) -> RestBehaviour.Config {
        var c = RestBehaviour.Config()
        c.baskChance = [:]; c.lookChance = [:]
        c.tripodChance = [:]; c.stretchChance = [:]; c.scratchChance = [:]; c.whipChance = [:]
        set(&c)
        return c
    }

    private func run(_ r: inout RestBehaviour, seconds: Double) {
        for _ in 0..<Int(seconds * 20) { r.update(deltaTime: 0.05) }
    }

    @Test func rearsUpLooksRoundAndComesDown() {
        var r = RestBehaviour(config: only { $0.tripodChance = [.top: 1]; $0.tripodTime = 2...2 }, seed: 1)
        let started = r.lizardStopped(in: .top, canSleep: true)
        #expect(started && r.activity == .tripod)
        run(&r, seconds: 1.5)
        #expect(r.rear == 1)
        run(&r, seconds: 3.5)
        #expect(r.rear == 0 && !r.holdsStill)
    }

    @Test func groundActionsNotOnAWindowSide() {
        var r = RestBehaviour(config: only {
            $0.tripodChance = [.side: 1]; $0.stretchChance = [.side: 1]; $0.scratchChance = [.side: 1]
        }, seed: 2)
        let started = r.lizardStopped(in: .side, canSleep: false)
        #expect(!started)
    }

    @Test func tailLashesBothWaysThenStops() {
        var r = RestBehaviour(config: only { $0.whipChance = [.side: 1] }, seed: 3)
        let started = r.lizardStopped(in: .side, canSleep: false)        // works on a window side too
        #expect(started && r.activity == .tailWhip)
        var lo: CGFloat = 0, hi: CGFloat = 0
        for _ in 0..<70 {                                   // a 3 s wag
            r.update(deltaTime: 0.05)
            lo = min(lo, r.whip); hi = max(hi, r.whip)
        }
        #expect(lo < -0.5 && hi > 0.5)
        #expect(r.activity == .none && r.whip == 0)
    }

    @Test func scratchReachesForwardThenDragsBack() {
        var r = RestBehaviour(config: only { $0.scratchChance = [.top: 1]; $0.scratchStrokes = 4...4 }, seed: 4)
        let started = r.lizardStopped(in: .top, canSleep: true)
        #expect(started && r.scratchLeg != nil)
        var maxForward: CGFloat = 0, minForward: CGFloat = 0, maxLift: CGFloat = 0
        for _ in 0..<56 {                                  // 4 strokes × 0.7 s
            r.update(deltaTime: 0.05)
            maxForward = max(maxForward, r.scratchForward)
            minForward = min(minForward, r.scratchForward)
            maxLift = max(maxLift, r.scratchLift)
        }
        #expect(maxForward > 4 && minForward < -1 && maxLift > 2)
        run(&r, seconds: 0.2)
        #expect(r.scratchLeg == nil && !r.holdsStill)
    }

    @Test func stretchStandsTallThenSettles() {
        var r = RestBehaviour(config: only { $0.stretchChance = [.top: 1] }, seed: 5)
        let started = r.lizardStopped(in: .top, canSleep: true)
        #expect(started && r.activity == .stretch)
        run(&r, seconds: 1.5)
        #expect(r.stand == 1 && r.lift == 1)
        run(&r, seconds: 3)
        #expect(!r.holdsStill)
    }
}
