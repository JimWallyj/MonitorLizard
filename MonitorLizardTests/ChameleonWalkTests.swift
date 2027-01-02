//
//  ChameleonWalkTests.swift
//  MonitorLizardTests
//
//  Version 2 step 5a: the chameleon's rocking walk.
//

import Foundation
import Testing
@testable import MonitorLizard

struct ChameleonWalkTests {

    /// Where a foot is on the desktop, worked out from what the model is told.
    private func onDesktop(_ foot: ChameleonGait.Foot, _ walker: ChameleonWalker) -> (x: Double, depth: Double) {
        let h = walker.heading
        return (walker.bodyX + foot.along * cos(h) - foot.left * sin(h), foot.along * sin(h) + foot.left * cos(h))
    }

    @Test func rocksForwardAndBackButGetsAhead() {
        var back = 0.0, ahead = 0.0
        for i in 0..<1000 {
            let d = ChameleonGait.travel(Double(i + 1) / 1000) - ChameleonGait.travel(Double(i) / 1000)
            if d < 0 { back -= d } else { ahead += d }
        }
        #expect(abs(ahead - back - ChameleonGait.strideLength) < 0.01)
        #expect(back / ahead > 0.25 && back / ahead < 0.37)     // slides back about a third
    }

    @Test func plantedFeetNeverSlide() {
        var walker = ChameleonWalker(x: 500, seed: 3)
        var last = walker
        var turned = false, rested = false
        for _ in 0..<12_000 {                                   // ten minutes, there and back
            walker.update(by: 0.05, on: 0...700)
            for (now, before) in zip(walker.stance.feet, last.stance.feet) where now.lift == 0 && before.lift == 0 {
                let a = onDesktop(now, walker), b = onDesktop(before, last)
                #expect(hypot(a.x - b.x, a.depth - b.depth) < 0.05)
            }
            if case .turning = walker.activity { turned = true }
            if case .resting = walker.activity { rested = true }
            last = walker
        }
        #expect(turned && rested)
    }

    @Test func staysOnTheLineWithoutJumping() {
        var walker = ChameleonWalker(x: 300, facing: -1, seed: 5)
        var facings = Set<Double>()
        for _ in 0..<20_000 {
            let before = walker.bodyX
            walker.update(by: 0.05, on: 0...600)
            #expect(abs(walker.bodyX - before) < 1.6)
            #expect(walker.x > 60 && walker.x < 540)
            facings.insert(walker.facing)
        }
        #expect(facings == [1, -1])
    }

    @Test func staysPutWhereThereIsNoRoom() {
        var walker = ChameleonWalker(x: 90, seed: 1)
        for _ in 0..<2000 { walker.update(by: 0.05, on: 0...180) }
        if case .turning = walker.activity { Issue.record("turning round and round on a line too short to walk on") }
        #expect(walker.x > 60 && walker.x < 120)
    }
}
