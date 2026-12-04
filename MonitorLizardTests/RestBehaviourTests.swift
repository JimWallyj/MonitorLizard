//
//  RestBehaviourTests.swift
//  MonitorLizardTests
//
//  Phase 4 step 2: basking and looking around.
//

import CoreGraphics
import Testing
@testable import MonitorLizard

struct RestBehaviourTests {

    private func run(_ r: inout RestBehaviour, seconds: Double) {
        for _ in 0..<Int(seconds * 20) { r.update(deltaTime: 0.05) }
    }

    @Test func baskSinksDownThenGetsBackUp() {
        var config = RestBehaviour.Config()
        config.baskChance = [.side: 1]
        config.baskTime = 5...5
        var r = RestBehaviour(config: config, seed: 1)
        let started = r.lizardStopped(in: .side)
        #expect(started)
        #expect(r.activity == .bask)
        run(&r, seconds: 3)
        #expect(r.bask == 1)
        #expect(r.holdsStill)
        run(&r, seconds: 2.5)
        #expect(r.activity == .none)
        #expect(r.holdsStill)                 // still pushing itself back up
        run(&r, seconds: 2)
        #expect(r.bask == 0)
        #expect(!r.holdsStill)
    }

    @Test func nothingSpecialOnTheGlass() {
        for seed in UInt64(1)...50 {
            var r = RestBehaviour(seed: seed)
            let started = r.lizardStopped(in: .belly)
            #expect(!started)
        }
    }

    @Test func lookingAroundRaisesTheHeadAndScans() {
        var config = RestBehaviour.Config()
        config.baskChance = [:]
        config.lookChance = [.top: 1]
        config.lookTime = 9...9
        var r = RestBehaviour(config: config, seed: 2)
        let started = r.lizardStopped(in: .top)
        #expect(started)
        var minScan: CGFloat = 0, maxScan: CGFloat = 0
        for _ in 0..<(20 * 8) {
            r.update(deltaTime: 0.05)
            minScan = min(minScan, r.scan)
            maxScan = max(maxScan, r.scan)
        }
        #expect(r.lift == 1)
        #expect(minScan < -0.3 && maxScan > 0.3)     // looked both ways
        run(&r, seconds: 3)
        #expect(r.lift == 0 && r.scan == 0)
    }

    @Test func aMoveCutsItShort() {
        var config = RestBehaviour.Config()
        config.baskChance = [.top: 1]
        var r = RestBehaviour(config: config, seed: 3)
        let started = r.lizardStopped(in: .top)
        #expect(started)
        run(&r, seconds: 2)
        r.cancel()
        run(&r, seconds: 2)
        #expect(!r.holdsStill)
    }

    @Test func brainWaitsForTheBaskToEnd() {
        var config = BehaviourBrain.Config()
        config.stay = [.top: 5...5, .side: 5...5, .belly: 5...5]
        var b = BehaviourBrain(startingIn: .side, config: config, seed: 4)
        for _ in 0..<10 { b.update(current: .side, isMoving: false, canLeave: false, deltaTime: 1) }
        #expect(b.wanted == .side)
        let chose = b.update(current: .side, isMoving: false, canLeave: true, deltaTime: 0.1)
        #expect(chose)
        #expect(b.wanted == .top)
    }
}
