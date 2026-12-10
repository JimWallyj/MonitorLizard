//
//  SleepTests.swift
//  MonitorLizardTests
//
//  Phase 4 step 3: sleep (the bask pose held longer), waking with a stretch.
//

import CoreGraphics
import Testing
@testable import MonitorLizard

struct SleepTests {

    private func quietConfig() -> RestBehaviour.Config {
        var config = RestBehaviour.Config()
        config.baskChance = [:]
        config.lookChance = [:]
        config.tripodChance = [:]; config.stretchChance = [:]; config.scratchChance = [:]; config.whipChance = [:]
        return config
    }

    private func run(_ r: inout RestBehaviour, seconds: Double) {
        for _ in 0..<Int(seconds * 20) { r.update(deltaTime: 0.05) }
    }

    @Test func onlySleepsWhereItMay() {
        var config = quietConfig()
        config.forceSleep = true
        var r = RestBehaviour(config: config, seed: 1)
        let started = r.lizardStopped(in: .side, canSleep: false)     // a window side or the glass
        #expect(!started)
    }

    @Test func liesDownSleepsThenWakesWithAStretch() {
        var config = quietConfig()
        config.forceSleep = true
        config.sleepTime = 10...10
        var r = RestBehaviour(config: config, seed: 2)
        let started = r.lizardStopped(in: .top, canSleep: true)
        #expect(started && r.activity == .sleep)
        run(&r, seconds: 5)
        #expect(r.isAsleep && r.bask == 1)
        run(&r, seconds: 9)                     // flat and straight by 3 s, asleep 10 s, then the stretch
        #expect(!r.isAsleep && r.stage == .stretching && r.lift > 0.5)
        run(&r, seconds: 3)                     // stretch 2.5 s, head down 0.9 s
        #expect(r.activity == .none)
        #expect(!r.holdsStill)
    }

    @Test func getsSleepyAfterBeingAwakeAWhile() {
        var config = quietConfig()
        config.sleepAfter = 10...10
        config.sleepChance = 1
        var r = RestBehaviour(config: config, seed: 3)
        let early = r.lizardStopped(in: .top, canSleep: true)
        #expect(!early)
        run(&r, seconds: 11)
        let later = r.lizardStopped(in: .top, canSleep: true)
        #expect(later && r.activity == .sleep)
    }

    @Test func straightensOutThroughTheHips() {
        // A body bent into a curve, head first, hips at point 6.
        let bent = (0..<16).map { i -> CGPoint in
            let a = CGFloat(i) * 0.12
            return CGPoint(x: -cos(a) * CGFloat(i) * 8, y: sin(a) * CGFloat(i) * 8)
        }
        let (points, _) = Straighten.straightened(bent, amount: 1, pivot: 6)
        #expect(points[6] == bent[6])
        // All on one line.
        let d = CGPoint(x: points[0].x - points[15].x, y: points[0].y - points[15].y)
        for q in points {
            let cross = (q.x - points[15].x) * d.y - (q.y - points[15].y) * d.x
            #expect(abs(cross) / hypot(d.x, d.y) < 0.001)
        }
    }
}

/// Phase 5 step 3: Reduce Motion puts the lizard to sleep until it's turned off.
struct ReduceMotionSleepTests {

    @Test func sleepsUntilWokenThenStretches() {
        var r = RestBehaviour(seed: 7)
        r.sleepNow()
        for _ in 0..<(20 * 600) { r.update(deltaTime: 0.05) }     // ten minutes: still asleep
        #expect(r.isAsleep)
        r.wakeFromSleep()
        for _ in 0..<(20 * 3) { r.update(deltaTime: 0.05) }
        #expect(r.stage == .stretching || r.activity == .none)
        for _ in 0..<(20 * 6) { r.update(deltaTime: 0.05) }
        #expect(!r.holdsStill)
    }
}
