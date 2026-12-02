//
//  BehaviourBrainTests.swift
//  MonitorLizardTests
//
//  Phase 4 step 1: choosing where to go.
//

import CoreGraphics
import Testing
@testable import MonitorLizard

struct BehaviourBrainTests {

    private func brain(startingIn view: LizardView, stay: Double) -> BehaviourBrain {
        var config = BehaviourBrain.Config()
        config.stay = [.top: stay...stay, .side: stay...stay, .belly: stay...stay]
        return BehaviourBrain(startingIn: view, config: config, seed: 3)
    }

    @Test func staysAWhileThenChoosesSomewhereElse() {
        var b = brain(startingIn: .top, stay: 10)
        for _ in 0..<9 { b.update(current: .top, isMoving: false, deltaTime: 1) }
        #expect(b.wanted == .top)
        var chose = false
        for _ in 0..<3 { chose = b.update(current: .top, isMoving: false, deltaTime: 1) || chose }
        #expect(chose)
        #expect(b.wanted != .top)
    }

    @Test func clockStopsWhileMoving() {
        var b = brain(startingIn: .side, stay: 10)
        for _ in 0..<100 { b.update(current: .side, isMoving: true, deltaTime: 1) }
        #expect(b.wanted == .side)
    }

    @Test func aFallChangesThePlan() {
        var b = brain(startingIn: .side, stay: 100)
        b.update(current: .top, isMoving: false, deltaTime: 1)      // landed on the wallpaper
        #expect(b.wanted == .top)
    }

    @Test func givesUpWhenItCantGetThere() {
        var b = brain(startingIn: .top, stay: 1)
        b.config.next[.top] = [(.side, 1)]
        b.update(current: .top, isMoving: false, deltaTime: 2)
        #expect(b.wanted == .side)
        // No ledge to climb: after 45 s it drops the plan and stays put. (With this test's 1 s stays it
        // would choose again a second later, so stop as soon as it gives up.)
        var gaveUpAfter: Int?
        for second in 1...60 {
            b.update(current: .top, isMoving: false, deltaTime: 1)
            if b.wanted == .top { gaveUpAfter = second; break }
        }
        #expect(gaveUpAfter == 46)
    }

    @Test func nearerSurfacesAreChosenMoreOften() {
        let near = Ledge(y: 300, xRange: 100...600, windowID: 1)
        let far = Ledge(y: 900, xRange: 1000...1500, windowID: 2)
        var nearCount = 0
        for i in 0..<100 {
            if LedgeFinder.choose(near: CGPoint(x: 300, y: 320), in: [near, far], random: Double(i) / 100) == near {
                nearCount += 1
            }
        }
        #expect(nearCount > 70)
        #expect(nearCount < 100)      // but the far one gets a turn
    }
}
