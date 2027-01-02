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
        let h = walker.heading, stance = walker.stance
        return (walker.bodyX + stance.shiftRight + foot.along * cos(h) - foot.left * sin(h),
                stance.shiftAway + foot.along * sin(h) + foot.left * cos(h))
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

    @Test func bendsIntoTheTurnHeadFirst() {
        for direction in [1.0, -1] {
            var mostBent = 0.0
            for i in 0...100 {
                let shape = ChameleonGait.turnShape(Double(i) / 100, direction: direction)
                let round = [shape.head, shape.shoulders, shape.hips, shape.tail].map { $0 * direction }
                #expect(round == round.sorted(by: >))             // the head leads, the tail comes last
                mostBent = max(mostBent, round[0] - round[2])
                // His back doesn't stretch: curved, hips and shoulders are a little closer together.
                let gap = shape.shouldersPlace - shape.hipsPlace
                #expect(hypot(gap.along, gap.left) > 42 && hypot(gap.along, gap.left) < 47.2)
            }
            #expect(mostBent > 1.3 && mostBent < 1.7)             // about 85°
            // Straight before, and straight again after, facing the other way.
            let end = ChameleonGait.turnShape(1, direction: direction)
            #expect(abs(end.head - end.tail) < 1e-9 && abs(abs(end.head) - .pi) < 1e-9)
            for leg in ChameleonGait.Leg.allCases {
                for progress in [0.0, 1] {
                    let walking = ChameleonGait.foot(leg, 0.425)
                    let turning = ChameleonGait.turningFoot(leg, 0.425, progress: progress, direction: direction)
                    #expect(abs(walking.along - turning.along) < 1e-6 && abs(walking.left - turning.left) < 1e-6)
                }
            }
        }
    }

    /// No marching on the spot: whenever a foot lifts in a turn, it comes down somewhere else; and
    /// two feet always stay on the ground, one at the front and one at the back.
    @Test func everyStepInATurnGoesSomewhere() {
        for direction in [1.0, -1] {
            for strides in ChameleonGait.restPhases {
                func feet(_ i: Int) -> [(foot: ChameleonGait.Foot, place: ChameleonGait.Place)] {
                    let progress = Double(i) / 900
                    let shape = ChameleonGait.turnShape(progress, direction: direction)
                    return ChameleonGait.Leg.allCases.map { leg in
                        let f = ChameleonGait.turningFoot(leg, strides, progress: progress, direction: direction)
                        let seen = ChameleonGait.Place(along: f.along, left: f.left).turned(by: shape.hips)
                        return (f, seen + ChameleonGait.turnOffset(shape))
                    }
                }
                var stoodAt = feet(0).map(\.place)
                var steps = 0
                for i in 1...900 {
                    let now = feet(i), before = feet(i - 1)
                    #expect(now[0].foot.lift == 0 || now[1].foot.lift == 0)
                    #expect(now[2].foot.lift == 0 || now[3].foot.lift == 0)
                    for leg in 0..<4 where now[leg].foot.lift == 0 {
                        let gone = now[leg].place - stoodAt[leg]
                        if before[leg].foot.lift > 0 {               // just landed
                            steps += 1
                            #expect(hypot(gone.along, gone.left) > 12)
                            stoodAt[leg] = now[leg].place
                        } else {
                            #expect(hypot(gone.along, gone.left) < 0.001)
                        }
                    }
                }
                #expect(steps == 9 || steps == 10)
            }
        }
    }

    @Test func staysPutWhereThereIsNoRoom() {
        var walker = ChameleonWalker(x: 90, seed: 1)
        for _ in 0..<2000 { walker.update(by: 0.05, on: 0...180) }
        if case .turning = walker.activity { Issue.record("turning round and round on a line too short to walk on") }
        #expect(walker.x > 60 && walker.x < 120)
    }
}
